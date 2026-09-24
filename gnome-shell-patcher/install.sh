#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXT_UUID="custom-suspend@local"
EXT_DIR="$HOME/.local/share/gnome-shell/extensions/$EXT_UUID"
DAEMON="/usr/local/bin/gnome-pause-daemon"
TRIGGER="/usr/local/bin/gnome-pause"
SERVICE="/etc/systemd/system/gnome-pause.service"
GUARD_SCRIPT="/usr/local/bin/gnome-pause-sleep-guard"
GUARD_SERVICE="/etc/systemd/system/gnome-pause-sleep-guard.service"
LOGIND_DROP_IN="/etc/systemd/logind.conf.d/gnome-pause.conf"
ACPI_EVENT="/etc/acpi/events/gnome-pause-lid"
ACPI_ACTION="/usr/local/bin/gnome-pause-lid"

echo "==> Extension installieren..."
mkdir -p "$EXT_DIR"
cp "$SCRIPT_DIR/extension/extension.js" "$EXT_DIR/"
cp "$SCRIPT_DIR/extension/metadata.json" "$EXT_DIR/"

echo "==> Root-Daemon schreiben..."
sudo tee "$DAEMON" > /dev/null << 'EOF'
#!/bin/bash
PIPE=/run/gnome-pause.pipe
rm -f "$PIPE"
mkfifo "$PIPE"
chmod 666 "$PIPE"
exec 3<>"$PIPE"

dbus_screensaver() {
    local method="$1"
    for uid in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $2}' | sort -u); do
        local socket="/run/user/$uid/bus"
        [ -S "$socket" ] || continue
        runuser -u "$(id -nu "$uid")" -- \
            env DBUS_SESSION_BUS_ADDRESS="unix:path=$socket" \
            gdbus call --session \
                --dest org.gnome.ScreenSaver \
                --object-path /org/gnome/ScreenSaver \
                --method "org.gnome.ScreenSaver.$method" \
            2>/dev/null && return 0
    done
    return 1
}

is_locked() {
    loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}' | \
        xargs -r -I{} loginctl show-session {} -p LockedHint --value 2>/dev/null | \
        grep -q "^yes$"
}

while read -r cmd <&3; do
    case "$cmd" in
        suspend)
            if is_locked; then
                echo mem > /sys/power/state
            else
                dbus_screensaver Lock
                sleep 0.5
                echo mem > /sys/power/state
            fi
            ;;
    esac
done
EOF
sudo chmod 755 "$DAEMON"

echo "==> Trigger-Skript schreiben (kein sudo nötig)..."
sudo tee "$TRIGGER" > /dev/null << 'EOF'
#!/bin/bash
echo suspend > /run/gnome-pause.pipe
EOF
sudo chmod 755 "$TRIGGER"

# Alter Sleep-Hook (loginctl lock-sessions im pre-Hook) verursachte die Endlosschleife:
# logind → suspend → Hook: loginctl lock-sessions → gsd-power: Bildschirm gesperrt → suspend → ...
echo "==> Alten Sleep-Hook entfernen (Ursache der Endlosschleife)..."
sudo rm -f /usr/lib/systemd/system-sleep/gnome-pause-lock

# Sleep-Guard: hält einen systemd delay-Inhibitor auf "sleep".
# Logind wartet auf alle delay-Inhibitoren bevor es tatsächlich suspendiert.
# Wenn PrepareForSleep(true) kommt: Bildschirm sperren, kurz warten, dann beenden
# (= Inhibitor freigeben). Systemd startet den Dienst nach dem Aufwachen neu
# → Inhibitor wird sofort wieder gesetzt, bereit für den nächsten Suspend.
# Greift für ALLE Suspend-Auslöser: Deckelklappen, GNOME-Timeout, manuell.
echo "==> Sleep-Guard-Skript schreiben..."
sudo tee "$GUARD_SCRIPT" > /dev/null << 'EOF'
#!/bin/bash

dbus_screensaver() {
    local method="$1"
    for uid in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $2}' | sort -u); do
        local socket="/run/user/$uid/bus"
        [ -S "$socket" ] || continue
        runuser -u "$(id -nu "$uid")" -- \
            env DBUS_SESSION_BUS_ADDRESS="unix:path=$socket" \
            gdbus call --session \
                --dest org.gnome.ScreenSaver \
                --object-path /org/gnome/ScreenSaver \
                --method "org.gnome.ScreenSaver.$method" \
            2>/dev/null && return 0
    done
    return 1
}

is_locked() {
    loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}' | \
        xargs -r -I{} loginctl show-session {} -p LockedHint --value 2>/dev/null | \
        grep -q "^yes$"
}

dbus-monitor --system \
    "type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'" \
    2>/dev/null |
while IFS= read -r line; do
    if [[ "$line" == *"boolean true"* ]]; then
        is_locked || dbus_screensaver Lock
        sleep 0.5
        exit 0
    fi
done
EOF
sudo chmod 755 "$GUARD_SCRIPT"

echo "==> Sleep-Guard-Dienst einrichten..."
sudo tee "$GUARD_SERVICE" > /dev/null << 'EOF'
[Unit]
Description=GNOME Pause – Bildschirm vor Suspend sperren
After=dbus.service graphical.target
StartLimitIntervalSec=0

[Service]
Type=simple
# systemd-inhibit hält den delay-Inhibitor solange gnome-pause-sleep-guard läuft.
# Beim Exit des Guard-Skripts wird der Inhibitor freigegeben und logind suspendiert.
ExecStart=systemd-inhibit \
    --what=sleep \
    --why="Bildschirm vor Suspend sperren" \
    --mode=delay \
    /usr/local/bin/gnome-pause-sleep-guard
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

echo "==> Haupt-Daemon-Dienst einrichten..."
sudo tee "$SERVICE" > /dev/null << 'EOF'
[Unit]
Description=GNOME Pause – privilegierter Suspend-Daemon
After=local-fs.target

[Service]
Type=simple
ExecStart=/usr/local/bin/gnome-pause-daemon
Restart=always
RestartSec=2

[Install]
WantedBy=graphical.target
EOF

echo "==> logind: HandleLidSwitch deaktivieren..."
sudo mkdir -p /etc/systemd/logind.conf.d
sudo tee "$LOGIND_DROP_IN" > /dev/null << 'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
SleepOperation=suspend
EOF
sudo systemctl kill -s HUP systemd-logind

echo "==> acpid-Aktion für Deckel schreiben..."
sudo tee "$ACPI_ACTION" > /dev/null << 'EOF'
#!/bin/bash
grep -q closed /proc/acpi/button/lid/*/state 2>/dev/null \
    && echo suspend > /run/gnome-pause.pipe
EOF
sudo chmod 755 "$ACPI_ACTION"

echo "==> acpid-Event für Deckel registrieren..."
sudo tee "$ACPI_EVENT" > /dev/null << 'EOF'
event=button[ /]lid
action=/usr/local/bin/gnome-pause-lid
EOF
sudo systemctl restart acpid

echo "==> Polkit-Regel: Suspend ohne Auth für aktive lokale Sessions..."
sudo mkdir -p /etc/polkit-1/rules.d
sudo tee /etc/polkit-1/rules.d/10-suspend.rules > /dev/null << 'EOF'
polkit.addRule(function(action, subject) {
    if ((action.id === "org.freedesktop.login1.suspend" ||
         action.id === "org.freedesktop.login1.suspend-multiple-sessions") &&
        subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now gnome-pause.service
sudo systemctl enable --now gnome-pause-sleep-guard.service

echo "==> Extension aktivieren..."
gnome-extensions enable "$EXT_UUID" 2>/dev/null || \
    echo "    Hinweis: GNOME Shell neu starten (Alt+F2 -> 'r') und dann erneut aktivieren."

echo ""
echo "Fertig! Suspend-Auslöser:"
echo "  Manuell (System-Menü):  Extension → gnome-pause → Daemon → ScreenSaver.Lock + echo mem"
echo "  Deckel zuklappen:       acpid → gnome-pause → Daemon → ScreenSaver.Lock + echo mem"
echo "  GNOME-Timeout:          Sleep-Guard sperrt → logind suspend"
echo ""
echo "Test: echo suspend > /run/gnome-pause.pipe"
