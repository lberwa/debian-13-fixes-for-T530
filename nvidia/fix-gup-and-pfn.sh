#!/bin/bash
# Fix: get_user_pages (kernel 6.5+ without vmas) + follow_pfn (removed in 6.5)
# Run with: sudo bash /home/lew/nvidia/fix-gup-and-pfn.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "[1/3] conftest.sh: get_user_pages test #4 for kernel 6.5+ (no vmas)..."
python3 - "$SRC/conftest.sh" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '# conftest #4: no-tsk, no-vmas get_user_pages (kernel 6.5+)'
if marker in content:
    print("  already patched"); sys.exit(0)

old = (
    '            echo "#define NV_GET_USER_PAGES_HAS_WRITE_AND_FORCE_ARGS" | append_conftest "functions"\n'
    '            echo "#define NV_GET_USER_PAGES_HAS_TASK_STRUCT" | append_conftest "functions"\n'
)
new = (
    '            ' + marker + '\n'
    '            # Kernel 6.5+: get_user_pages(start, nr_pages, flags, pages) - kein vmas\n'
    '            echo "$CONFTEST_PREAMBLE\n'
    '            #include <linux/mm.h>\n'
    '            long get_user_pages(unsigned long start,\n'
    '                                unsigned long nr_pages,\n'
    '                                unsigned int gup_flags,\n'
    '                                struct page **pages) {\n'
    '                return 0;\n'
    '            }" > conftest$$.c\n'
    '\n'
    '            $CC $CFLAGS -c conftest$$.c > /dev/null 2>&1\n'
    '            rm -f conftest$$.c\n'
    '\n'
    '            if [ -f conftest$$.o ]; then\n'
    '                echo "#undef NV_GET_USER_PAGES_HAS_WRITE_AND_FORCE_ARGS" | append_conftest "functions"\n'
    '                echo "#undef NV_GET_USER_PAGES_HAS_TASK_STRUCT" | append_conftest "functions"\n'
    '                echo "#define NV_GET_USER_PAGES_HAS_NO_VMAS_ARG" | append_conftest "functions"\n'
    '                rm -f conftest$$.o\n'
    '            else\n'
    '                echo "#define NV_GET_USER_PAGES_HAS_WRITE_AND_FORCE_ARGS" | append_conftest "functions"\n'
    '                echo "#define NV_GET_USER_PAGES_HAS_TASK_STRUCT" | append_conftest "functions"\n'
    '                echo "#undef NV_GET_USER_PAGES_HAS_NO_VMAS_ARG" | append_conftest "functions"\n'
    '            fi\n'
)
if old not in content:
    print("  ERROR: search pattern not found"); sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[2/3] nv-mm.h: adding code path for get_user_pages without vmas..."
python3 - "$SRC/common/inc/nv-mm.h" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_GUP_NO_VMAS */'
if marker in content:
    print("  already patched"); sys.exit(0)

# Extend the "no-task-struct, no-write-force" path (lines 80-98) with the no-vmas case
old = (
    '#else\n'
    '    #if defined(NV_GET_USER_PAGES_HAS_WRITE_AND_FORCE_ARGS)\n'
    '        #define NV_GET_USER_PAGES get_user_pages\n'
    '    #else\n'
    '        #include <linux/mm.h>\n'
    '\n'
    '        static inline long NV_GET_USER_PAGES(unsigned long start,\n'
    '                                             unsigned long nr_pages,\n'
    '                                             int write,\n'
    '                                             int force,\n'
    '                                             struct page **pages,\n'
    '                                             struct vm_area_struct **vmas)\n'
    '        {\n'
    '            unsigned int flags = 0;\n'
    '\n'
    '            if (write)\n'
    '                flags |= FOLL_WRITE;\n'
    '            if (force)\n'
    '                flags |= FOLL_FORCE;\n'
    '\n'
    '            return get_user_pages(start, nr_pages, flags, pages, vmas);\n'
    '        }\n'
    '    #endif\n'
    '#endif'
)
new = (
    '#elif defined(NV_GET_USER_PAGES_HAS_NO_VMAS_ARG)\n'
    '    ' + marker + '\n'
    '    /* Kernel 6.5+: get_user_pages ohne vmas */\n'
    '    static inline long NV_GET_USER_PAGES(unsigned long start,\n'
    '                                         unsigned long nr_pages,\n'
    '                                         int write,\n'
    '                                         int force,\n'
    '                                         struct page **pages,\n'
    '                                         struct vm_area_struct **vmas)\n'
    '    {\n'
    '        unsigned int flags = 0;\n'
    '        if (write) flags |= FOLL_WRITE;\n'
    '        if (force) flags |= FOLL_FORCE;\n'
    '        return get_user_pages(start, nr_pages, flags, pages);\n'
    '    }\n'
    '#else\n'
    '    #if defined(NV_GET_USER_PAGES_HAS_WRITE_AND_FORCE_ARGS)\n'
    '        #define NV_GET_USER_PAGES get_user_pages\n'
    '    #else\n'
    '        #include <linux/mm.h>\n'
    '\n'
    '        static inline long NV_GET_USER_PAGES(unsigned long start,\n'
    '                                             unsigned long nr_pages,\n'
    '                                             int write,\n'
    '                                             int force,\n'
    '                                             struct page **pages,\n'
    '                                             struct vm_area_struct **vmas)\n'
    '        {\n'
    '            unsigned int flags = 0;\n'
    '\n'
    '            if (write)\n'
    '                flags |= FOLL_WRITE;\n'
    '            if (force)\n'
    '                flags |= FOLL_FORCE;\n'
    '\n'
    '            return get_user_pages(start, nr_pages, flags, pages, vmas);\n'
    '        }\n'
    '    #endif\n'
    '#endif'
)
if old not in content:
    print("  ERROR: search pattern not found"); sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo "[3/3] os-mlock.c: securing follow_pfn fallback..."
python3 - "$SRC/nvidia/os-mlock.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_FOLLOW_PFN_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

# follow_pfn was removed in kernel 6.5 - secure the fallback
old = (
    '#if defined(NV_UNSAFE_FOLLOW_PFN_PRESENT)\n'
    '    return unsafe_follow_pfn(vma, address, pfn);\n'
    '#else\n'
    '    return follow_pfn(vma, address, pfn);\n'
    '#endif'
)
new = (
    marker + '\n'
    '#if defined(NV_UNSAFE_FOLLOW_PFN_PRESENT)\n'
    '    return unsafe_follow_pfn(vma, address, pfn);\n'
    '#elif defined(NV_FOLLOW_PFN_PRESENT)\n'
    '    return follow_pfn(vma, address, pfn);\n'
    '#else\n'
    '    /* follow_pfn und unsafe_follow_pfn nicht verfügbar (Kernel 6.5+) */\n'
    '    (void)vma; (void)address; (void)pfn;\n'
    '    return -EINVAL;\n'
    '#endif'
)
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
