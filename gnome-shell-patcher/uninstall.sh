#!/bin/bash
EXT_UUID="custom-suspend@local"
EXT_DIR="$HOME/.local/share/gnome-shell/extensions/$EXT_UUID"

gnome-extensions disable "$EXT_UUID" 2>/dev/null || true
rm -rf "$EXT_DIR"

sudo systemctl disable --now gnome-pause.service 2>/dev/null || true
sudo systemctl disable --now gnome-pause-sleep-guard.service 2>/dev/null || true

sudo rm -f /usr/local/bin/gnome-pause
sudo rm -f /usr/local/bin/gnome-pause-daemon
sudo rm -f /usr/local/bin/gnome-pause-sleep-guard
sudo rm -f /usr/local/bin/gnome-pause-lid
sudo rm -f /etc/systemd/system/gnome-pause.service
sudo rm -f /etc/systemd/system/gnome-pause-sleep-guard.service
sudo rm -f /usr/lib/systemd/system-sleep/gnome-pause-lock
sudo rm -f /etc/sudoers.d/gnome-pause
sudo rm -f /etc/systemd/logind.conf.d/gnome-pause.conf
sudo rm -f /etc/acpi/events/gnome-pause-lid
sudo rm -f /etc/polkit-1/rules.d/10-suspend.rules

sudo systemctl daemon-reload
sudo systemctl kill -s HUP systemd-logind
sudo systemctl restart acpid

echo "Deinstalliert. GNOME Shell neu starten (Alt+F2 -> r)."
