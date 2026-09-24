#!/bin/bash
# Fix: vm_flags read-only in nvidia-uvm/uvm8.c (Kernel 6.3+)
# Run with: sudo bash /home/lew/nvidia/fix-uvm-vmflags.sh

set -e
if [ "$(id -u)" != "0" ]; then echo "Please run with sudo"; exit 1; fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "nvidia-uvm/uvm8.c: fixing vm_flags |= for Kernel 6.3+..."
python3 - "$SRC/nvidia-uvm/uvm8.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_UVM_VMFLAGS_FIX */'
if marker in content:
    print("  already patched"); sys.exit(0)

old = '    vma->vm_flags |= VM_MIXEDMAP | VM_DONTEXPAND;\n'
new = (
    '    ' + marker + '\n'
    '    #if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 3, 0)\n'
    '    vm_flags_set(vma, VM_MIXEDMAP | VM_DONTEXPAND);\n'
    '    #else\n'
    '    vma->vm_flags |= VM_MIXEDMAP | VM_DONTEXPAND;\n'
    '    #endif\n'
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
