#!/bin/bash
# Fix: missing includes + GEM vmap signature
# Run with: sudo bash /home/lew/nvidia/fix-includes-and-vmap.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "[1/4] nv-mm.h: Adding #include <linux/mm.h> to NO_VMAS branches..."
python3 - "$SRC/common/inc/nv-mm.h" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

changed = False

# Fix A: get_user_pages NO_VMAS branch needs linux/mm.h
old_a = ('#elif defined(NV_GET_USER_PAGES_HAS_NO_VMAS_ARG)\n'
         '    /* NV_GUP_NO_VMAS */\n')
new_a = ('#elif defined(NV_GET_USER_PAGES_HAS_NO_VMAS_ARG)\n'
         '    /* NV_GUP_NO_VMAS */\n'
         '    #include <linux/mm.h>\n')
if old_a in content and new_a not in content:
    content = content.replace(old_a, new_a, 1)
    changed = True

# Fix B: get_user_pages_remote static inline needs linux/mm.h
old_b = ('    #else\n'
         '        static inline long NV_GET_USER_PAGES_REMOTE(struct task_struct *tsk,\n')
new_b = ('    #else\n'
         '        #include <linux/mm.h>\n'
         '        static inline long NV_GET_USER_PAGES_REMOTE(struct task_struct *tsk,\n')
if old_b in content and new_b not in content:
    content = content.replace(old_b, new_b, 1)
    changed = True

if not changed:
    print("  no changes needed or already patched")
else:
    with open(path, 'w') as f:
        f.write(content)
    print("  OK")
PYEOF

echo "[2/4] nvidia-drm-linux.c: Adding #include <linux/mm.h>..."
python3 - "$SRC/nvidia-drm/nvidia-drm-linux.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '#include <linux/mm.h> /* NV_DRM_LINUX_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

old = '#include <linux/module.h>\n'
new = '#include <linux/module.h>\n' + marker + '\n'
if old not in content:
    print("  ERROR: anchor not found"); sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[3/4] nvidia-drm-fb.c: Adding #include <drm/drm_modeset_helper.h>..."
python3 - "$SRC/nvidia-drm/nvidia-drm-fb.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '#include <drm/drm_modeset_helper.h> /* NV_DRM_FB_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

old = '#include <drm/drm_crtc_helper.h>\n'
new = '#include <drm/drm_crtc_helper.h>\n' + marker + '\n'
if old not in content:
    print("  ERROR: anchor not found"); sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[4/4] conftest.sh: GEM vmap dma_buf_map -> iosys_map..."
python3 - "$SRC/conftest.sh" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_VMAP_IOSYS_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

old = ('            CODE="\n'
       '            #include <drm/drm_gem.h>\n'
       '            int conftest_drm_gem_object_vmap_has_map_arg(\n'
       '                    struct drm_gem_object *obj, struct dma_buf_map *map) {\n'
       '                return obj->funcs->vmap(obj, map);\n'
       '            }"')
new = ('            ' + marker + '\n'
       '            CODE="\n'
       '            #include <drm/drm_gem.h>\n'
       '            #include <linux/iosys-map.h>\n'
       '            int conftest_drm_gem_object_vmap_has_map_arg(\n'
       '                    struct drm_gem_object *obj, struct iosys_map *map) {\n'
       '                return obj->funcs->vmap(obj, map);\n'
       '            }"')
if old not in content:
    print("  ERROR: search pattern not found"); sys.exit(1)
content = content.replace(old, new, 1)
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
