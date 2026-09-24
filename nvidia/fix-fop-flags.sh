#!/bin/bash
# Fix: FOP_UNSIGNED_OFFSET in nv_drm_fops for kernel 6.12
#
# In kernel 6.12 drm_open_helper() checks whether f_op->fop_flags & FOP_UNSIGNED_OFFSET
# is set (drivers/gpu/drm/drm_file.c:312). If this flag is missing, the function returns
# EINVAL -- X cannot open /dev/dri/card0 and GDM fails.
#
# Run with: sudo bash /home/lew/nvidia/fix-fop-flags.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"
FILE="$SRC/nvidia-drm/nvidia-drm-drv.c"

echo "=== Fix: FOP_UNSIGNED_OFFSET in nv_drm_fops ==="
echo ""

python3 - "$FILE" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_FOP_UNSIGNED_OFFSET_FIX */'
if marker in content:
    print("  already patched, skipping")
    sys.exit(0)

old = '    .owner          = THIS_MODULE,\n\n    .open           = drm_open,'
new = ('    .owner          = THIS_MODULE,\n'
       + marker + '\n'
       + '#if defined(FOP_UNSIGNED_OFFSET)\n'
       + '    .fop_flags      = FOP_UNSIGNED_OFFSET,\n'
       + '#endif\n'
       + '\n'
       + '    .open           = drm_open,')

if old not in content:
    print("  ERROR: anchor '.owner / .open' not found in nv_drm_fops")
    sys.exit(1)

content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK - FOP_UNSIGNED_OFFSET added to nv_drm_fops")
PYEOF

echo ""
echo "Starting DKMS rebuild..."
dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install --force nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && \
    echo "SUCCESS! Module reinstalled." && \
    echo "" && \
    echo "Reload nvidia_drm (or reboot):" && \
    echo "  sudo systemctl restart gdm3" || {
    echo ""
    echo "BUILD FAILED."
    echo "Log: /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
    exit 1
}
