#!/bin/bash
# Fix: vm_flags read-only since Kernel 6.3
# Run with: sudo bash /home/lew/nvidia/fix-vmflags.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "nv-mmap.c: fixing vm_flags write accesses for Kernel 6.3+..."
python3 - "$SRC/nvidia/nv-mmap.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

if '/* NV_VMFLAGS_6X_FIX */' in content:
    print("  already patched")
    sys.exit(0)

replacements = [
    (
        '        vma->vm_flags |= VM_IO;\n',
        '        /* NV_VMFLAGS_6X_FIX */\n'
        '        #if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 3, 0)\n'
        '        vm_flags_set(vma, VM_IO);\n'
        '        #else\n'
        '        vma->vm_flags |= VM_IO;\n'
        '        #endif\n'
    ),
    (
        '        vma->vm_flags |= (VM_IO | VM_LOCKED | VM_RESERVED);\n'
        '        vma->vm_flags |= (VM_DONTEXPAND | VM_DONTDUMP);\n',
        '        #if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 3, 0)\n'
        '        vm_flags_set(vma, VM_IO | VM_LOCKED | VM_RESERVED | VM_DONTEXPAND | VM_DONTDUMP);\n'
        '        #else\n'
        '        vma->vm_flags |= (VM_IO | VM_LOCKED | VM_RESERVED);\n'
        '        vma->vm_flags |= (VM_DONTEXPAND | VM_DONTDUMP);\n'
        '        #endif\n'
    ),
    (
        '        vma->vm_flags &= ~VM_WRITE;\n'
        '        vma->vm_flags &= ~VM_MAYWRITE;\n',
        '        #if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 3, 0)\n'
        '        vm_flags_clear(vma, VM_WRITE | VM_MAYWRITE);\n'
        '        #else\n'
        '        vma->vm_flags &= ~VM_WRITE;\n'
        '        vma->vm_flags &= ~VM_MAYWRITE;\n'
        '        #endif\n'
    ),
]

errors = []
for old, new in replacements:
    if old not in content:
        errors.append(f"pattern not found: {old[:60]!r}...")
    else:
        content = content.replace(old, new, 1)

if errors:
    for e in errors:
        print(f"  ERROR: {e}")
    sys.exit(1)

with open(path, 'w') as f:
    f.write(content)
print("  OK - 3 locations patched")
PYEOF

echo ""
echo "Starting DKMS build..."
dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && echo "SUCCESS!" || \
    echo "Still errors - see /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
