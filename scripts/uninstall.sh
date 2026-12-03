#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH_SRC="${ROOT_DIR}/patches/0001-Bluetooth-btrtl-Add-support-for-the-RTL8852BD.patch"
KERNEL_DIR="${KERNEL_DIR:-/usr/src/linux}"

if [[ "${EUID}" -ne 0 ]]; then
    echo "error: please run as root (e.g. sudo ./scripts/uninstall.sh)" >&2
    exit 1
fi

KVER="$(make -s -C "${KERNEL_DIR}" kernelrelease)"
MOD_DST_DIR="/lib/modules/${KVER}/kernel/drivers/bluetooth"

echo "[1/4] Reverting patch in ${KERNEL_DIR} (if applied) ..."
if grep -q "RTL_8852BD_FW" "${KERNEL_DIR}/drivers/bluetooth/btrtl.c" 2>/dev/null; then
    patch -R -d "${KERNEL_DIR}" -p1 < "${PATCH_SRC}"
fi

echo "[2/4] Rebuilding stock btrtl module for ${KVER} ..."
make -C "${KERNEL_DIR}" -j"$(nproc)" M=drivers/bluetooth modules
if grep -q "^CONFIG_MODULE_COMPRESS_ZSTD=y" "${KERNEL_DIR}/.config" 2>/dev/null; then
    zstd -f -q "${KERNEL_DIR}/drivers/bluetooth/btrtl.ko" -o "${MOD_DST_DIR}/btrtl.ko.zst"
    chmod 0644 "${MOD_DST_DIR}/btrtl.ko.zst"
else
    install -Dm644 -o root -g root "${KERNEL_DIR}/drivers/bluetooth/btrtl.ko" "${MOD_DST_DIR}/btrtl.ko"
fi
depmod -a "${KVER}"

echo "[3/4] Removing firmware /lib/firmware/rtl_bt/rtl8852bd_eco4.bin ..."
rm -f /lib/firmware/rtl_bt/rtl8852bd_eco4.bin

echo "[4/4] Reloading modules ..."
if [[ "${KVER}" == "$(uname -r)" ]]; then
    modprobe -r btusb btrtl || true
    modprobe btusb || true
fi
