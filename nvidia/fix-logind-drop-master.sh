#!/bin/bash
# Fix: DRM_IOCTL_DROP_MASTER EINVAL breaks logind TakeDevice (systemd 257+)
# Solution: nv_drm_ioctl_wrapper ignores -EINVAL on drop_master

set -e

SRC="/usr/src/nvidia-legacy-390xx-390.157/nvidia-drm/nvidia-drm-drv.c"

if grep -q "nv_drm_ioctl_wrapper" "$SRC"; then
    echo "Patch already applied."
    exit 0
fi

# Backup
cp "$SRC" "${SRC}.bak-logind"

python3 - "$SRC" << 'PYEOF'
import sys

path = sys.argv[1]
with open(path) as f:
    content = f.read()

old = """static const struct file_operations nv_drm_fops = {
    .owner          = THIS_MODULE,
/* NV_FOP_UNSIGNED_OFFSET_FIX */
#if defined(FOP_UNSIGNED_OFFSET)
    .fop_flags      = FOP_UNSIGNED_OFFSET,
#endif

    .open           = drm_open,
    .release        = drm_release,
    .unlocked_ioctl = drm_ioctl,"""

new = """/* NV_LOGIND_DROP_MASTER_FIX:
 * systemd-logind 257+ (Debian 13) calls DRM_IOCTL_DROP_MASTER before handing
 * card0 to Xorg. If no DRM master is set yet, drm_ioctl returns -EINVAL and
 * logind aborts TakeDevice, leaving NVIDIA without proper DRM master (cap 0x0).
 * We silently succeed on -EINVAL so logind can complete TakeDevice and Xorg
 * initialises NVIDIA-0 with full Source Output / PRIME capability. */
static long nv_drm_ioctl_wrapper(struct file *filp, unsigned int cmd,
                                  unsigned long arg)
{
    if (cmd == DRM_IOCTL_DROP_MASTER) {
        long ret = drm_ioctl(filp, cmd, arg);
        if (ret == -EINVAL)
            ret = 0; /* no master to drop - succeed for logind */
        return ret;
    }
    return drm_ioctl(filp, cmd, arg);
}

static const struct file_operations nv_drm_fops = {
    .owner          = THIS_MODULE,
/* NV_FOP_UNSIGNED_OFFSET_FIX */
#if defined(FOP_UNSIGNED_OFFSET)
    .fop_flags      = FOP_UNSIGNED_OFFSET,
#endif

    .open           = drm_open,
    .release        = drm_release,
    .unlocked_ioctl = nv_drm_ioctl_wrapper,"""

if old not in content:
    print("ERROR: pattern not found!", file=sys.stderr)
    sys.exit(1)

with open(path, 'w') as f:
    f.write(content.replace(old, new, 1))
print("Patch successful.")
PYEOF

echo "=== DKMS rebuild ==="
dkms remove nvidia-legacy-390xx/390.157 --all 2>/dev/null || true
dkms add nvidia-legacy-390xx/390.157
dkms build nvidia-legacy-390xx/390.157
dkms install nvidia-legacy-390xx/390.157

echo ""
echo "Done. Please restart GDM or reboot the system."
echo "Then enable the Dell U2424HE in GNOME Settings > Displays."
