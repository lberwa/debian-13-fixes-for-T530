#!/bin/bash
# =====================================================================
# Master script: fully patch NVIDIA Legacy 390.157 for kernel 6.12+
# and build/install it in a SINGLE pass.
#
# Purpose: reproducible after a kernel update or a reinstall of the
#          driver package (fresh /usr/src tree).
#
# Run with:
#     sudo bash /home/lew/nvidia/rebuild-nvidia-390-all.sh
# Optionally for a specific kernel:
#     sudo bash /home/lew/nvidia/rebuild-nvidia-390-all.sh 6.12.107+deb13-amd64
#
# DisplayLink (opt-in):
#     sudo bash /home/lew/nvidia/rebuild-nvidia-390-all.sh --with-displaylink
#   Without the flag the build is pure NVIDIA (driver builds, primary
#   screen works). The flag adds fix-logind-drop-master.sh (the nvidia-drm
#   DROP_MASTER patch that restores PRIME/Source-Output cap) and enables
#   /etc/X11/xorg.conf.d/20-displaylink.conf, so the DisplayLink monitor
#   works as an evdi provider. The flag order does not matter, e.g.:
#     sudo bash rebuild-nvidia-390-all.sh --with-displaylink 6.12.107+deb13-amd64
#
# Cairo renderer (opt-in):
#     sudo bash /home/lew/nvidia/rebuild-nvidia-390-all.sh --with-cairo
#   Writes ~/.config/environment.d/gsk.conf with GSK_RENDERER=cairo for the
#   invoking user (SUDO_USER), owned by that user. This is the fix for the
#   GTK4 white-squares / vanishing-icons problem on the 390 driver (the ngl
#   renderer's FBOs are unsupported). Independent of the driver build; flags
#   can be combined:
#     sudo bash rebuild-nvidia-390-all.sh --with-displaylink --with-cairo
#
#   To undo it again:
#     sudo bash /home/lew/nvidia/rebuild-nvidia-390-all.sh --uninstall-cairo
#   Removes ~/.config/environment.d/gsk.conf for the invoking user (SUDO_USER).
#   Mutually exclusive with --with-cairo.
#
# How it works:
#   - Applies all fix-*.sh in dependency-correct order.
#     (Order = historical timestamp order, see list below.)
#   - Each fix-*.sh is idempotent: already-patched spots are skipped
#     ("already patched").
#   - The DKMS build at the END OF EACH fix script is replaced by a
#     no-op during the patch phase (otherwise the first build would
#     fail because later patches are still missing). The build runs
#     ONCE at the very end.
# =====================================================================

set -e

if [ "$(id -u)" != "0" ]; then
    echo "Please run with sudo: sudo bash $0"
    exit 1
fi

DIR="$(cd "$(dirname "$0")" && pwd)"
PKG="nvidia-legacy-390xx/390.157"
SRC="/usr/src/nvidia-legacy-390xx-390.157"

# --- Parse arguments: optional flags + optional kernel ---------------
WITH_DL=0
WITH_CAIRO=0
UNINSTALL_CAIRO=0
KVER=""
for arg in "$@"; do
    case "$arg" in
        --with-displaylink) WITH_DL=1 ;;
        --with-cairo)       WITH_CAIRO=1 ;;
        --uninstall-cairo)  UNINSTALL_CAIRO=1 ;;
        -*) echo "Unknown option: $arg"; exit 1 ;;
        *)  KVER="$arg" ;;
    esac
done
KVER="${KVER:-$(uname -r)}"

if [ "$WITH_CAIRO" = 1 ] && [ "$UNINSTALL_CAIRO" = 1 ]; then
    echo "ERROR: --with-cairo and --uninstall-cairo are mutually exclusive."
    exit 1
fi

echo "=== NVIDIA 390.157 full rebuild ==="
echo "Source tree  : $SRC"
echo "Target kernel: $KVER"
echo "DisplayLink  : $([ "$WITH_DL" = 1 ] && echo 'enabled (--with-displaylink)' || echo 'disabled (pure NVIDIA build)')"
echo "Cairo render : $([ "$WITH_CAIRO" = 1 ] && echo 'enabled (--with-cairo)' || { [ "$UNINSTALL_CAIRO" = 1 ] && echo 'uninstall (--uninstall-cairo)' || echo 'disabled'; })"
echo ""

# --- Preconditions ---------------------------------------------------
if [ ! -d "$SRC" ]; then
    echo "ERROR: source tree $SRC not found."
    echo "       Install the package first:"
    echo "       sudo apt install --reinstall nvidia-legacy-390xx-kernel-dkms"
    exit 1
fi
if [ ! -d "/usr/src/linux-headers-${KVER}" ] && [ ! -d "/lib/modules/${KVER}/build" ]; then
    echo "ERROR: kernel headers for ${KVER} not found."
    echo "       sudo apt install linux-headers-${KVER}"
    exit 1
fi

# --- Patch scripts in dependency-correct order -----------------------
# IMPORTANT: do not change the order.
#   fix-gup-and-pfn       -> creates the NV_GUP_NO_VMAS marker ...
#   fix-includes-and-vmap -> ... which fix-includes-and-vmap needs
#   fix-fop-flags         -> creates the nv_drm_fops FOP block ...
#   fix-logind-drop-master-> ... which fix-logind patches (DisplayLink only)
FIXES=(
    fix-nvidia-390-kernel612.sh   # conftest GCC14 + acpi_op_remove + nv-linux.h overrides
    fix-vmflags.sh                # nv-mmap.c: vm_flags read-only (6.3+)
    fix-gup-remote.sh             # get_user_pages_remote without vmas (6.5+)
    fix-gup-and-pfn.sh            # get_user_pages without vmas + follow_pfn removed (6.5+)
    fix-uvm-vmflags.sh            # nvidia-uvm/uvm8.c: vm_flags read-only (6.3+)
    fix-drm.sh                    # DRM API: output_poll_changed/fb_base/DRM_UNLOCKED/dumb_destroy
    fix-drm-version.sh            # linux/version.h in DRM files
    fix-includes-and-vmap.sh      # missing includes + GEM vmap iosys_map
    fix-fop-flags.sh              # FOP_UNSIGNED_OFFSET in nv_drm_fops (6.12)
)

# DisplayLink patch is opt-in (--with-displaylink). It MUST stay last so it
# runs after fix-fop-flags.sh (it patches the nv_drm_fops FOP block).
if [ "$WITH_DL" = 1 ]; then
    FIXES+=( fix-logind-drop-master.sh )   # DRM_IOCTL_DROP_MASTER EINVAL -> PRIME/DisplayLink
fi

# --- Mask DKMS as a no-op during the patch phase ---------------------
STUB_DIR="$(mktemp -d)"
trap 'rm -rf "$STUB_DIR"' EXIT
cat > "$STUB_DIR/dkms" <<'STUB'
#!/bin/bash
echo "    [master] dkms $* -> skipped (single build runs at the end)"
exit 0
STUB
chmod +x "$STUB_DIR/dkms"

echo "=== Phase 1: apply all patches ==="
for f in "${FIXES[@]}"; do
    if [ ! -f "$DIR/$f" ]; then
        echo "ERROR: $f not found in $DIR"
        exit 1
    fi
    echo ""
    echo ">>> $f"
    PATH="$STUB_DIR:$PATH" bash "$DIR/$f"
done

# --- Phase 2: build and install ONCE ---------------------------------
echo ""
echo "=== Phase 2: DKMS build for kernel ${KVER} ==="
dkms remove "$PKG" --all 2>/dev/null || true
dkms add "$PKG" 2>/dev/null || true
dkms build "$PKG" -k "$KVER"
dkms install --force "$PKG" -k "$KVER"

# --- Phase 3: DisplayLink X config (opt-in) --------------------------
if [ "$WITH_DL" = 1 ]; then
    echo ""
    echo "=== Phase 3: DisplayLink X config ==="
    DLCONF="/etc/X11/xorg.conf.d/20-displaylink.conf"
    if [ -f "$DLCONF" ]; then
        echo "  $DLCONF already active."
    elif [ -f "${DLCONF}.disabled" ]; then
        mv "${DLCONF}.disabled" "$DLCONF"
        echo "  enabled: ${DLCONF}.disabled -> $DLCONF"
    else
        echo "  WARNING: neither $DLCONF nor ${DLCONF}.disabled found."
        echo "           DisplayLink provider auto-detection may not work."
    fi
    if ! lsmod | grep -q '^evdi'; then
        echo "  Note: evdi module not currently loaded (it is a separate DKMS"
        echo "        module; rebuild via the DisplayLink installer if missing)."
    fi
fi

# --- Phase 4: GSK_RENDERER=cairo for the user session (opt-in) -------
if [ "$WITH_CAIRO" = 1 ]; then
    echo ""
    echo "=== Phase 4: GSK_RENDERER=cairo ==="
    CAIRO_USER="${SUDO_USER:-$USER}"
    USER_HOME="$(getent passwd "$CAIRO_USER" | cut -d: -f6)"
    if [ -z "$USER_HOME" ] || [ ! -d "$USER_HOME" ]; then
        echo "  WARNING: could not determine home for user '$CAIRO_USER' - skipping."
    else
        CONFDIR="$USER_HOME/.config/environment.d"
        install -d -o "$CAIRO_USER" -g "$CAIRO_USER" "$CONFDIR"
        printf 'GSK_RENDERER=cairo\n' > "$CONFDIR/gsk.conf"
        chown "$CAIRO_USER:$CAIRO_USER" "$CONFDIR/gsk.conf"
        echo "  wrote $CONFDIR/gsk.conf (owner: $CAIRO_USER)"
        echo "  Takes effect at next login (session reads environment.d then)."
    fi
fi

# --- Phase 4b: remove GSK_RENDERER=cairo (opt-in) --------------------
if [ "$UNINSTALL_CAIRO" = 1 ]; then
    echo ""
    echo "=== Phase 4: remove GSK_RENDERER=cairo ==="
    CAIRO_USER="${SUDO_USER:-$USER}"
    USER_HOME="$(getent passwd "$CAIRO_USER" | cut -d: -f6)"
    if [ -z "$USER_HOME" ] || [ ! -d "$USER_HOME" ]; then
        echo "  WARNING: could not determine home for user '$CAIRO_USER' - skipping."
    else
        CONFFILE="$USER_HOME/.config/environment.d/gsk.conf"
        if [ -f "$CONFFILE" ]; then
            rm -f "$CONFFILE"
            echo "  removed $CONFFILE"
            echo "  Takes effect at next login (session re-reads environment.d then)."
        else
            echo "  $CONFFILE not present - nothing to remove."
        fi
    fi
fi

echo ""
echo "=== DONE ==="
echo "Module installed for kernel ${KVER}."
echo "Reboot (or: sudo systemctl restart gdm3) to load the driver."
echo ""
echo "Note: GSK_RENDERER=cairo (the white-squares fix) is a user-session"
echo "      setting in ~/.config/environment.d/gsk.conf, not a driver build"
echo "      step. Add it here with --with-cairo, or manage it separately."
