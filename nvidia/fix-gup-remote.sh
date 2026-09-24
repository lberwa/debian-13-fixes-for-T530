#!/bin/bash
# Fix: get_user_pages_remote for kernel 6.5+ (no vmas argument)
# Patches /usr/src/ (used on every dkms build)
# Run with: sudo bash /home/lew/nvidia/fix-gup-remote.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "[1/2] /usr/src/conftest.sh: adding test #5 for kernel 6.5+..."
python3 - "$SRC/conftest.sh" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '# conftest #5: no-tsk, locked, no-vmas (kernel 6.5+)'
if marker in content:
    print("  already patched, skipping")
    sys.exit(0)

old = (
    '            else\n'
    '\n'
    '                echo "#define NV_GET_USER_PAGES_REMOTE_HAS_TSK_ARG" | append_conftest "functions"\n'
    '                echo "#undef NV_GET_USER_PAGES_REMOTE_HAS_LOCKED_ARG" | append_conftest "functions"\n'
    '            fi\n'
    '        ;;\n'
    '\n'
    '        usleep_range)'
)
new = (
    'else\n'
    '\n'
    '            ' + marker + '\n'
    '            # Kernel 6.5+: vmas entfernt (mm, start, nr_pages, flags, pages, locked)\n'
    '            echo "$CONFTEST_PREAMBLE\n'
    '            #include <linux/mm.h>\n'
    '            long get_user_pages_remote(struct mm_struct *mm,\n'
    '                                       unsigned long start,\n'
    '                                       unsigned long nr_pages,\n'
    '                                       unsigned int gup_flags,\n'
    '                                       struct page **pages,\n'
    '                                       int *locked) {\n'
    '                return 0;\n'
    '            }" > conftest$$.c\n'
    '\n'
    '            $CC $CFLAGS -c conftest$$.c > /dev/null 2>&1\n'
    '            rm -f conftest$$.c\n'
    '\n'
    '            if [ -f conftest$$.o ]; then\n'
    '                echo "#undef NV_GET_USER_PAGES_REMOTE_HAS_TSK_ARG" | append_conftest "functions"\n'
    '                echo "#define NV_GET_USER_PAGES_REMOTE_HAS_LOCKED_ARG" | append_conftest "functions"\n'
    '                echo "#define NV_GET_USER_PAGES_REMOTE_HAS_NO_VMAS_ARG" | append_conftest "functions"\n'
    '                rm -f conftest$$.o\n'
    '            else\n'
    '                echo "#define NV_GET_USER_PAGES_REMOTE_HAS_TSK_ARG" | append_conftest "functions"\n'
    '                echo "#undef NV_GET_USER_PAGES_REMOTE_HAS_LOCKED_ARG" | append_conftest "functions"\n'
    '                echo "#undef NV_GET_USER_PAGES_REMOTE_HAS_NO_VMAS_ARG" | append_conftest "functions"\n'
    '            fi\n'
    '            fi\n'
    '        ;;\n'
    '\n'
    '        usleep_range)'
)
if old not in content:
    print("  ERROR: search pattern not found")
    sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[2/2] /usr/src/common/inc/nv-mm.h: adding code path for no-vmas..."
python3 - "$SRC/common/inc/nv-mm.h" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_GUP_REMOTE_NO_VMAS */'
if marker in content:
    print("  already patched, skipping")
    sys.exit(0)

old = (
    '            #else\n'
    '               return get_user_pages_remote(mm, start, nr_pages, flags,\n'
    '                                            pages, vmas, NULL);\n'
    '            #endif\n'
    '\n'
    '        #else\n'
    '\n'
    '               return get_user_pages_remote(tsk, mm, start, nr_pages, flags,\n'
    '                                            pages, vmas);\n'
    '\n'
    '        #endif'
)
new = (
    '            #elif defined(NV_GET_USER_PAGES_REMOTE_HAS_NO_VMAS_ARG)\n'
    '               ' + marker + '\n'
    '               return get_user_pages_remote(mm, start, nr_pages, flags,\n'
    '                                            pages, NULL);\n'
    '            #else\n'
    '               return get_user_pages_remote(mm, start, nr_pages, flags,\n'
    '                                            pages, vmas, NULL);\n'
    '            #endif\n'
    '\n'
    '        #else\n'
    '\n'
    '               return get_user_pages_remote(tsk, mm, start, nr_pages, flags,\n'
    '                                            pages, vmas);\n'
    '\n'
    '        #endif'
)
if old not in content:
    print("  ERROR: search pattern not found")
    sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo ""
echo "Starting DKMS build..."
dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && echo "SUCCESS! Done." || \
    echo "Still errors - see /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
