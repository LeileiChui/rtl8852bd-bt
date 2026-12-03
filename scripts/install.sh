#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH_SRC="${ROOT_DIR}/patches/0001-Bluetooth-btrtl-Add-support-for-the-RTL8852BD.patch"
FW_SRC="${ROOT_DIR}/firmware/rtl8852bd_eco4.bin"
KERNEL_DIR="${KERNEL_DIR:-/usr/src/linux}"

if [[ "${EUID}" -ne 0 ]]; then
    echo "error: please run as root (e.g. sudo ./scripts/install.sh)" >&2
    exit 1
fi

if [[ ! -d "${KERNEL_DIR}" ]]; then
    echo "error: kernel source directory not found: ${KERNEL_DIR}" >&2
    exit 1
fi

if [[ ! -f "${FW_SRC}" ]]; then
    echo "error: firmware binary not found: ${FW_SRC}" >&2
    exit 1
fi

echo "[1/5] Installing firmware to /lib/firmware/rtl_bt/rtl8852bd_eco4.bin ..."
install -Dm644 -o root -g root "${FW_SRC}" /lib/firmware/rtl_bt/rtl8852bd_eco4.bin

echo "[2/5] Saving patch to /usr/src/patches/rtl8852bd-bt.patch ..."
install -Dm644 -o root -g root "${PATCH_SRC}" /usr/src/patches/rtl8852bd-bt.patch

echo "[3/5] Checking and patching ${KERNEL_DIR}/drivers/bluetooth/btrtl.c ..."
if grep -q "RTL_8852BD_FW" "${KERNEL_DIR}/drivers/bluetooth/btrtl.c"; then
    echo "      already patched, skipping patch step."
else
    patch -N -d "${KERNEL_DIR}" -p1 < "${PATCH_SRC}"
fi

KVER="$(make -s -C "${KERNEL_DIR}" kernelrelease)"
MOD_DST_DIR="/lib/modules/${KVER}/kernel/drivers/bluetooth"
mkdir -p "${MOD_DST_DIR}"

echo "[4/5] Building drivers/bluetooth for kernel ${KVER} ..."
make -C "${KERNEL_DIR}" -j"$(nproc)" M=drivers/bluetooth modules

mkdir -p "${ROOT_DIR}/.tmp"
if [[ -f "${MOD_DST_DIR}/btrtl.ko.zst" && ! -f "${ROOT_DIR}/.tmp/btrtl.ko.zst.${KVER}.bak" ]]; then
    cp "${MOD_DST_DIR}/btrtl.ko.zst" "${ROOT_DIR}/.tmp/btrtl.ko.zst.${KVER}.bak"
fi

if grep -q "^CONFIG_MODULE_COMPRESS_ZSTD=y" "${KERNEL_DIR}/.config" 2>/dev/null; then
    zstd -f -q "${KERNEL_DIR}/drivers/bluetooth/btrtl.ko" -o "${MOD_DST_DIR}/btrtl.ko.zst"
    chmod 0644 "${MOD_DST_DIR}/btrtl.ko.zst"
    rm -f "${MOD_DST_DIR}/btrtl.ko"
else
    install -Dm644 -o root -g root "${KERNEL_DIR}/drivers/bluetooth/btrtl.ko" "${MOD_DST_DIR}/btrtl.ko"
fi

depmod -a "${KVER}"

echo "[5/5] Finalizing ..."
if [[ "${KVER}" == "$(uname -r)" ]]; then
    modprobe -r btusb btrtl || true
    modprobe btusb
    rfkill unblock bluetooth || true
    sleep 1
    dmesg | grep -E "RTL8852BD|fw version" | tail -n 5 || true
else
    echo "      installed module for ${KVER} (running kernel is $(uname -r)); reboot to activate."
fi
