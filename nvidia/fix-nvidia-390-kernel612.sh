#!/bin/bash
# Fix for NVIDIA Legacy 390.xx on Kernel 6.12 / GCC 14
# Run with: sudo bash /home/lew/nvidia/fix-nvidia-390-kernel612.sh

set -e

if [ "$(id -u)" != "0" ]; then
    echo "Please run with sudo: sudo bash $0"
    exit 1
fi

SRC="/usr/src/nvidia-legacy-390xx-390.157"
KVER="6.12.107+deb13-amd64"

echo "=== NVIDIA 390.xx Fix for Kernel 6.12 / GCC 14 ==="
echo ""

# ----------------------------------------------------------------
# Fix 1: conftest.sh - GCC 14 compatibility
# Without this fix, conftest with GCC 14 falsely detects removed kernel
# APIs as present (implicit declaration = error in C17).
# ----------------------------------------------------------------
echo "[1/4] conftest.sh: -Wno-implicit-function-declaration for GCC 14..."
python3 - "$SRC/conftest.sh" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()
old = '-nostdinc -isystem $ISYSTEM"'
new = '-nostdinc -isystem $ISYSTEM -Wno-implicit-function-declaration"'
if new in content:
    print("  already patched, skipping")
    sys.exit(0)
if old not in content:
    print(f"  ERROR: search pattern not found")
    sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

# ----------------------------------------------------------------
# Fix 2: conftest.sh - acpi_op_remove detection for void return type
# In Kernel 5.18+ acpi_op_remove is void(*)(struct acpi_device*).
# The old test "return conftest_op_remove_routine(device)" in an
# int function fails because you cannot return void.
# ----------------------------------------------------------------
echo "[2/4] conftest.sh: acpi_op_remove void wrapper..."
python3 - "$SRC/conftest.sh" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()
old = ('int conftest_acpi_device_ops_remove(struct acpi_device *device) {\n'
       '                return conftest_op_remove_routine(device);\n'
       '            }"')
new = ('void conftest_acpi_device_ops_remove(struct acpi_device *device) {\n'
       '                conftest_op_remove_routine(device);\n'
       '            }"')
if new in content:
    print("  already patched, skipping")
    sys.exit(0)
if old not in content:
    print(f"  ERROR: search pattern not found")
    sys.exit(1)
content = content.replace(old, new, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

# ----------------------------------------------------------------
# Fix 3: nv-linux.h - disable removed kernel 6.x APIs via version check
# The conftest cannot always correctly detect which APIs are missing.
# Therefore we force the correct values via LINUX_VERSION_CODE.
# Placement: directly after #include "conftest.h" in nv-linux.h
# ----------------------------------------------------------------
echo "[3/4] nv-linux.h: kernel version overrides for removed APIs..."
python3 - "$SRC/common/inc/nv-linux.h" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_KERNEL_6X_API_OVERRIDES */'
if marker in content:
    print("  already patched, skipping")
    sys.exit(0)

anchor = '#include <linux/version.h>'
if anchor not in content:
    print("  ERROR: anchor '#include <linux/version.h>' not found")
    sys.exit(1)

patch_block = '''
''' + marker + '''
/*
 * Kernel 6.x / GCC 14: Entfernte Kernel-APIs manuell deaktivieren.
 * GCC 14 erkennt fehlende Funktionen als Fehler, was die automatische
 * conftest-Erkennung kaputt macht. Deshalb hier direkte Versionsprüfungen.
 *   ioremap_nocache: entfernt in 5.6 (Ersatz: ioremap)
 *   phys_to_dma: nicht mehr in linux/dma-mapping.h ab 5.13
 *   dma_is_direct: aus öffentlicher API entfernt in 5.13
 */
#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 6, 0)
# undef NV_IOREMAP_NOCACHE_PRESENT
#endif
#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 13, 0)
# undef NV_PHYS_TO_DMA_PRESENT
# undef NV_DMA_IS_DIRECT_PRESENT
#endif
'''

content = content.replace(anchor, anchor + patch_block, 1)
with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

# ----------------------------------------------------------------
# Fix 4: nv-acpi.c - void acpi_op_remove return type for Kernel 5.18+
# In Kernel 5.18+ acpi_op_remove is void and takes only 1 argument.
# ----------------------------------------------------------------
echo "[4/4] nv-acpi.c: void acpi_op_remove return type..."
python3 - "$SRC/nvidia/nv-acpi.c" << 'PYEOF'
import sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()

marker = '/* NV_ACPI_6X_FIXES */'
if marker in content:
    print("  already patched, skipping")
    sys.exit(0)

# Fix A: forward declaration
old_fwd = ('#if !defined(NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT) || (NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT == 2)\n'
           'static int         nv_acpi_remove_two_args(struct acpi_device *device, int type);\n'
           '#else\n'
           'static int         nv_acpi_remove_one_arg(struct acpi_device *device);\n'
           '#endif')
new_fwd = (marker + '\n'
           '#if !defined(NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT) || (NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT == 2)\n'
           'static int         nv_acpi_remove_two_args(struct acpi_device *device, int type);\n'
           '#elif LINUX_VERSION_CODE >= KERNEL_VERSION(5, 18, 0)\n'
           'static void        nv_acpi_remove_one_arg(struct acpi_device *device);\n'
           '#else\n'
           'static int         nv_acpi_remove_one_arg(struct acpi_device *device);\n'
           '#endif')
if old_fwd not in content:
    print("  ERROR: forward declaration not found")
    sys.exit(1)
content = content.replace(old_fwd, new_fwd, 1)

# Fix B: function definition
old_def = ('#if !defined(NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT) || (NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT == 2)\n'
           'static int nv_acpi_remove_two_args(struct acpi_device *device, int type)\n'
           '#else\n'
           'static int nv_acpi_remove_one_arg(struct acpi_device *device)\n'
           '#endif\n'
           '{')
new_def = ('#if !defined(NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT) || (NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT == 2)\n'
           'static int nv_acpi_remove_two_args(struct acpi_device *device, int type)\n'
           '#elif LINUX_VERSION_CODE >= KERNEL_VERSION(5, 18, 0)\n'
           'static void nv_acpi_remove_one_arg(struct acpi_device *device)\n'
           '#else\n'
           'static int nv_acpi_remove_one_arg(struct acpi_device *device)\n'
           '#endif\n'
           '{')
if old_def not in content:
    print("  ERROR: function definition not found")
    sys.exit(1)
content = content.replace(old_def, new_def, 1)

# Fix C: protect "return status;" at the end of the remove function.
# May only be compiled for the int variants (not for void).
# void case: NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT==1 && kernel>=5.18
old_ret = ('        device->driver_data = NULL;\n'
           '    }\n'
           '\n'
           '    return status;\n'
           '}\n'
           '\n'
           'static void nv_acpi_event')
new_ret = ('        device->driver_data = NULL;\n'
           '    }\n'
           '\n'
           '/* Kein return bei void-Rückgabetyp (Kernel 5.18+, 1-Arg) */\n'
           '#if !(defined(NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT) && \\\n'
           '      NV_ACPI_DEVICE_OPS_REMOVE_ARGUMENT_COUNT == 1 && \\\n'
           '      LINUX_VERSION_CODE >= KERNEL_VERSION(5, 18, 0))\n'
           '    return status;\n'
           '#endif\n'
           '}\n'
           '\n'
           'static void nv_acpi_event')
if old_ret not in content:
    print("  ERROR: 'return status' in remove function not found")
    sys.exit(1)
content = content.replace(old_ret, new_ret, 1)

with open(path, 'w') as f:
    f.write(content)
print("  OK")
PYEOF

echo ""
echo "=== All patches applied. Starting DKMS build... ==="
echo ""

dkms build nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    dkms install nvidia-legacy-390xx/390.157 -k "${KVER}" && \
    echo "" && \
    echo "SUCCESS! nvidia-legacy-390xx installed for kernel ${KVER}." && \
    echo "Boot the system with kernel 6.12 to use the driver." || {
    echo ""
    echo "BUILD FAILED."
    echo "Log: /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log"
    exit 1
}
