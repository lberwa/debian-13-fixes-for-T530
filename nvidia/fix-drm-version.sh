#!/bin/bash
# Fix: linux/version.h missing in DRM files for LINUX_VERSION_CODE
# Run with: sudo bash /home/lew/nvidia/fix-drm-version.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

for file in nvidia-drm/nvidia-drm-drv.c nvidia-drm/nvidia-drm-connector.c; do
    path="$SRC/$file"
    echo "[$file] Adding linux/version.h..."
    python3 - "$path" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '#include <linux/version.h> /* NV_DRM_VERSION_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

# Insert after the first #include
idx = content.find('#include')
if idx == -1:
    print("  ERROR: no #include found"); sys.exit(1)

# Find start of line
line_end = content.find('\n', idx) + 1
insert = marker + '\n'
content = content[:line_end] + insert + content[line_end:]
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF
done

echo ""
echo "Starting DKMS build..."
dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && echo "SUCCESS!" || \
    echo "Still errors - /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
