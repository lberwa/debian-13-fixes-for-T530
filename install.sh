


#########################################################################################
# root?
set -e

if [ "$(id -u)" != "0" ]; then
    echo "Please run with sudo: sudo bash $0"
    exit 1
fi


#########################################################################################
WITH_DL=0
WITH_CAIRO=0
WITH_SUSPEND_FIX=0
WITH_NVIDIA_FIX=0
UNINSTALL_SUSPEND_FIX=0
UNINSTALL_CAIRO=0
KVER=""

# args
for arg in "$@"; do
    case "$arg" in
        --with-displaylink)      WITH_DL=1 ;;
        --with-cairo)            WITH_CAIRO=1 ;;
        --with-suspend-fix)      WITH_SUSPEND_FIX=1 ;;
        --with-nvidia-fix)       WITH_NVIDIA_FIX=1 ;;
        --uninstall-suspend-fix) UNINSTALL_SUSPEND_FIX=1 ;;
        --uninstall-cairo)       UNINSTALL_CAIRO=1 ;;
        -*) echo "Unknown option: $arg"; exit 1 ;;
        *)  KVER="$arg" ;;
    esac
done

#########################################################################################
if [ "$WITH_SUSPEND_FIX" -eq 1 ] && [ "$UNINSTALL_SUSPEND_FIX" -eq 1 ]; then
    echo "Error: --with-suspend-fix and --uninstall-suspend-fix cannot be used together."
    exit 1
fi

if [ "$WITH_CAIRO" -eq 1 ] && [ "$UNINSTALL_CAIRO" -eq 1 ]; then
    echo "Error: --with-cairo and --uninstall-cairo cannot be used together."
    exit 1
fi


#########################################################################################
# Resolve paths independent of the caller's cwd.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NVIDIA="$SCRIPT_DIR/nvidia/rebuild-nvidia-390-all.sh"
SUSPEND_DIR="$SCRIPT_DIR/gnome-shell-patcher"

# --- Cairo helpers: write/remove GSK_RENDERER=cairo for the invoking user ------
# Owned by SUDO_USER (not root). Standalone - no driver rebuild required.
apply_cairo() {
    local u="${SUDO_USER:-$USER}"
    local home; home="$(getent passwd "$u" | cut -d: -f6)"
    if [ -z "$home" ] || [ ! -d "$home" ]; then
        echo "  WARNING: could not determine home for user '$u' - skipping cairo."
        return
    fi
    local confdir="$home/.config/environment.d"
    install -d -o "$u" -g "$u" "$confdir"
    printf 'GSK_RENDERER=cairo\n' > "$confdir/gsk.conf"
    chown "$u:$u" "$confdir/gsk.conf"
    echo "  wrote $confdir/gsk.conf (owner: $u) - takes effect at next login."
}
remove_cairo() {
    local u="${SUDO_USER:-$USER}"
    local home; home="$(getent passwd "$u" | cut -d: -f6)"
    if [ -z "$home" ] || [ ! -d "$home" ]; then
        echo "  WARNING: could not determine home for user '$u' - skipping cairo removal."
        return
    fi
    local conffile="$home/.config/environment.d/gsk.conf"
    if [ -f "$conffile" ]; then
        rm -f "$conffile"
        echo "  removed $conffile - takes effect at next login."
    else
        echo "  $conffile not present - nothing to remove."
    fi
}

#########################################################################################
# Default (no arguments): full install = NVIDIA + DisplayLink + Cairo + suspend fix.
if [ "$#" -eq 0 ]; then
    echo "=== Full install: NVIDIA + DisplayLink + Cairo + suspend fix ==="
    bash "$NVIDIA" --with-displaylink --with-cairo
    bash "$SUSPEND_DIR/install.sh"
    echo ""
    echo "=== Full install done ==="
    exit 0
fi

#########################################################################################
# NVIDIA driver rebuild - triggered by --with-nvidia-fix and/or --with-displaylink.
# Cairo is handled here directly (below), so it is NOT forwarded to the rebuild.
if [ "$WITH_NVIDIA_FIX" -eq 1 ] || [ "$WITH_DL" -eq 1 ]; then
    NVIDIA_ARGS=()
    [ "$WITH_DL" -eq 1 ] && NVIDIA_ARGS+=(--with-displaylink)
    [ -n "$KVER" ] && NVIDIA_ARGS+=("$KVER")
    echo "=== NVIDIA rebuild: rebuild-nvidia-390-all.sh ${NVIDIA_ARGS[*]} ==="
    bash "$NVIDIA" "${NVIDIA_ARGS[@]}"
fi

#########################################################################################
# Cairo renderer toggle (no driver rebuild needed).
if [ "$WITH_CAIRO" -eq 1 ]; then
    echo "=== Enable GSK_RENDERER=cairo ==="
    apply_cairo
fi
if [ "$UNINSTALL_CAIRO" -eq 1 ]; then
    echo "=== Remove GSK_RENDERER=cairo ==="
    remove_cairo
fi

#########################################################################################
# Suspend fix (lives in gnome-shell-patcher/).
if [ "$WITH_SUSPEND_FIX" -eq 1 ]; then
    echo "=== Install suspend fix (gnome-shell-patcher) ==="
    bash "$SUSPEND_DIR/install.sh"
fi
if [ "$UNINSTALL_SUSPEND_FIX" -eq 1 ]; then
    echo "=== Uninstall suspend fix (gnome-shell-patcher) ==="
    bash "$SUSPEND_DIR/uninstall.sh"
fi

echo ""
echo "=== install.sh done ==="


