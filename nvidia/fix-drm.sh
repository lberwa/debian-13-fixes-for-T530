#!/bin/bash
# Fix: DRM API changes for Kernel 6.x
# Run with: sudo bash /home/lew/nvidia/fix-drm.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "[1/3] nvidia-drm-drv.c: output_poll_changed, fb_base, DRM_UNLOCKED, dumb_destroy..."
python3 - "$SRC/nvidia-drm/nvidia-drm-drv.c" << 'PYEOF'
import sys, re
path = sys.argv[1]
with open(path) as f:
    content = f.read()

if '/* NV_DRM_6X_FIXES */' in content:
    print("  already patched"); sys.exit(0)

errors = []

# Fix 1: DRM_UNLOCKED removed in Kernel 6.8 - define as 0
# Insert at the start of the file after the includes
old1 = '#include "nvidia-drm-conftest.h" /* NV_DRM_AVAILABLE and NV_DRM_DRM_GEM_H_PRESENT */\n'
new1 = ('#include "nvidia-drm-conftest.h" /* NV_DRM_AVAILABLE and NV_DRM_DRM_GEM_H_PRESENT */\n'
        '/* NV_DRM_6X_FIXES */\n'
        '#ifndef DRM_UNLOCKED\n'
        '#define DRM_UNLOCKED 0  /* entfernt in Kernel 6.8 */\n'
        '#endif\n')
if old1 not in content:
    errors.append("DRM_UNLOCKED: anchor not found")
else:
    content = content.replace(old1, new1, 1)

# Fix 2: output_poll_changed removed in Kernel 6.1
old2 = '    .output_poll_changed = nv_drm_output_poll_changed,\n'
new2 = ('#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 1, 0)\n'
        '    .output_poll_changed = nv_drm_output_poll_changed,\n'
        '#endif\n')
if old2 not in content:
    errors.append("output_poll_changed: not found")
else:
    content = content.replace(old2, new2, 1)

# Fix 3: fb_base removed in Kernel 5.14
old3 = '    dev->mode_config.fb_base = 0;\n'
new3 = ('#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 14, 0)\n'
        '    dev->mode_config.fb_base = 0;\n'
        '#endif\n')
if old3 not in content:
    errors.append("fb_base: not found")
else:
    content = content.replace(old3, new3, 1)

# Fix 4: dumb_destroy removed in Kernel 6.2
old4 = '    nv_drm_driver.dumb_destroy     = nv_drm_dumb_destroy;\n'
new4 = ('#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 2, 0)\n'
        '    nv_drm_driver.dumb_destroy     = nv_drm_dumb_destroy;\n'
        '#endif\n')
if old4 not in content:
    errors.append("dumb_destroy: not found")
else:
    content = content.replace(old4, new4, 1)

if errors:
    for e in errors: print(f"  ERROR: {e}")
    sys.exit(1)

with open(path, 'w') as f:
    f.write(content)
print("  OK - 4 fixes applied")
PYEOF

echo "[2/3] nvidia-drm-connector.c: override_edid removed in Kernel 5.19..."
python3 - "$SRC/nvidia-drm/nvidia-drm-connector.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

if '/* NV_DRM_OVERRIDE_EDID_FIX */' in content:
    print("  already patched"); sys.exit(0)

old = '    if (connector->override_edid) {\n'
new = ('/* NV_DRM_OVERRIDE_EDID_FIX */\n'
       '#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 19, 0)\n'
       '    if (connector->override_edid) {\n')

# We also need to find the closing } and put the #endif after it
# Search for the block: if (connector->override_edid) { ... }
import re
# Find the if location and the matching closing }
idx = content.find('    if (connector->override_edid) {')
if idx == -1:
    print("  ERROR: override_edid not found"); sys.exit(1)

# Find the end of the if block (matching })
depth = 0
end_idx = idx
for i, ch in enumerate(content[idx:]):
    if ch == '{': depth += 1
    elif ch == '}':
        depth -= 1
        if depth == 0:
            end_idx = idx + i + 1
            break

old_block = content[idx:end_idx]
new_block = ('#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 19, 0)\n'
             '/* NV_DRM_OVERRIDE_EDID_FIX */\n'
             + old_block + '\n'
             '#endif /* LINUX_VERSION_CODE < KERNEL_VERSION(5, 19, 0) */\n')

content = content[:idx] + new_block + content[end_idx:]
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[3/3] Guard function nv_drm_output_poll_changed..."
python3 - "$SRC/nvidia-drm/nvidia-drm-drv.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_DRM_POLL_FN_GUARD */'
if marker in content:
    print("  already patched"); sys.exit(0)

old = 'static void nv_drm_output_poll_changed(struct drm_device *dev)\n'
new = (marker + '\n'
       '#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 1, 0)\n'
       'static void nv_drm_output_poll_changed(struct drm_device *dev)\n')

# Find end of the function and insert #endif
idx = content.find('static void nv_drm_output_poll_changed')
if idx == -1:
    print("  ERROR: function not found"); sys.exit(1)

# Find opening { of the function
fn_start = content.find('{', idx)
depth = 0
end_idx = fn_start
for i, ch in enumerate(content[fn_start:]):
    if ch == '{': depth += 1
    elif ch == '}':
        depth -= 1
        if depth == 0:
            end_idx = fn_start + i + 1
            break

old_fn = content[idx:end_idx]
new_fn = (marker + '\n'
          '#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 1, 0)\n'
          + old_fn + '\n'
          '#endif\n')

content = content[:idx] + new_fn + content[end_idx:]
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo ""
echo "Starting DKMS build..."
dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && echo "SUCCESS!" || \
    echo "Still errors - /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
