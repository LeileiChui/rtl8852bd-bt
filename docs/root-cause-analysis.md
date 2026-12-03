# Realtek RTL8852BD (`0bda:b853`) 蓝牙无法使用根因分析

## 1. 硬件与故障表象

- **机型**：LENOVO `83SH`（XiaoXinPro 14GT IPH11）
- **无线/蓝牙组合卡**：
  - PCIe Wi-Fi：Realtek RTL8852BE `[10ec:b852]`（子系统 `[17aa:b853]`，驱动 `rtw89_8852be`）
  - USB 蓝牙：Realtek Bluetooth Radio `0bda:b853`（驱动 `btusb` + `btrtl`）
- **故障现象**：
  - `bluetooth.service`（`bluetoothd`）运行正常，`rfkill list` 显示 `0: hci0: Bluetooth` 未被软/硬屏蔽。
  - `dmesg` 无任何红色报错日志，停留在 `loading rtl_bt/rtl8852bu_config.bin`。
  - `bluetoothctl list`、`sudo bluetoothctl mgmt.extinfo` 返回控制器数量为 `0`，`busctl tree org.bluez` 下不存在 `/org/bluez/hci0`。
  - `/sys/kernel/debug/bluetooth/hci0/` 下仅有 `force_poll_sync`，未生成 `features`、`hci_version` 等初始化完成后的节点。

---

## 2. 内核源码级故障链路

### 2.1 芯片步进识别为 `rom_version = 3`（RTL8852BD）

开机或加载 `btusb` 时，`dmesg` 输出如下：

```text
Bluetooth: hci0: RTL: examining hci_ver=0b hci_rev=000b lmp_ver=0b lmp_subver=8852
Bluetooth: hci0: RTL: rom_version status=0 version=3
Bluetooth: hci0: RTL: btrtl_initialize: key id 0
Bluetooth: hci0: RTL: loading rtl_bt/rtl8852bu_fw.bin
Bluetooth: hci0: RTL: loading rtl_bt/rtl8852bu_config.bin
```

1. `btrtl_initialize()` 在 `drivers/bluetooth/btrtl.c` 的 `ic_id_table` 中将 `(lmp_subver=0x8852, hci_rev=0x000b, hci_ver=0x0b, HCI_USB)` 匹配到标准 `8852B` 条目。
2. 通过 HCI Vendor 命令 `0xfc6d`（`rtl_read_rom_version`）读取到芯片硬件 **`rom_version = 3`**（即 RTL8852B 新步进版 RTL8852BD）。
3. 随后加载 `linux-firmware` 提供的 `/lib/firmware/rtl_bt/rtl8852bu_fw.bin`（`RTBTCore` v2 容器格式）。

### 2.2 固件解析因缺少 `eco = 4` 分段静默返回 `-ENODATA`

在 `drivers/bluetooth/btrtl.c` 的 `rtlbt_parse_firmware_v2()` -> `btrtl_parse_section()` 中，驱动按 `eco == rom_version + 1` 筛选补丁段：

```c
if (common_subsec->eco != btrtl_dev->rom_version + 1)
    continue;
```

由于硬件 `rom_version = 3`，驱动要求固件中必须存在 **`eco = 4` (`0x04`)** 的分段。然而解析上游 `linux-firmware` 的 `rtl8852bu_fw.bin` 二进制结构：

- `sec 0 (opcode=0x1)` 仅含 2 个分段：
  - `sub 0`: `eco = 0x01`（对应 `rom_version = 0`）
  - `sub 1`: `eco = 0x02`（对应 `rom_version = 1`）
- 整个 `linux-firmware` 的 `rtl8852*_fw*.bin` 中均不包含 `eco = 0x04` 分段。

因此 `btrtl_parse_section()` 返回长度 `0`，随后 `rtlbt_parse_firmware_v2()` 执行：

```c
if (!len)
    return -ENODATA;
```

不同于 v1 `Realtech` 格式在找不到补丁时会打印 `didn't find patch for chip id %d`，v2 `RTBTCore` 解析函数在此处**未输出任何错误日志便静默返回 `-ENODATA`**，导致 `btrtl_setup_realtek()` 直接向 HCI 核心层返回 `-ENODATA`。

### 2.3 `HCI_SETUP` 标志未清除导致 BlueZ 完全不可见

在 `net/bluetooth/hci_sync.c` 的 `hci_power_on_sync()` 中：

```c
err = hci_dev_open_sync(hdev);
if (err < 0)
    return err;
/* ... */
if (hci_dev_test_and_clear_flag(hdev, HCI_SETUP)) {
    /* ... */
    mgmt_index_added(hdev);
}
```

因为 `hci_dev_open_sync()` -> `hci_dev_init_sync()` -> `hci_dev_setup_sync()` 返回 `-ENODATA`，`hci_power_on_sync()` 提前退出：

1. `HCI_SETUP` 标志位永远保持置位，且不会向用户空间发送 `MGMT_EV_INDEX_ADDED`。
2. 当 `bluetoothd` 通过管理套接字调用 `read_index_list()` / `read_ext_index_list()`（`net/bluetooth/mgmt.c`）枚举控制器时：
   ```c
   if (hci_dev_test_flag(d, HCI_SETUP) ||
       hci_dev_test_flag(d, HCI_CONFIG) ||
       hci_dev_test_flag(d, HCI_USER_CHANNEL))
       continue;
   ```
   所有仍处于 `HCI_SETUP` 状态的设备被直接跳过，因此用户空间完全看不到 `hci0`（而 `rfkill` 节点在更早的 `hci_register_dev()` 阶段已注册，故 `rfkill list` 仍显示 `hci0`）。

---

## 3. 修复机制说明

Realtek 官方 Windows 蓝牙驱动包内的 `rtl8852bd_mp_chip_new.dat`（`BTNIC003` 容器）携带了 RTL8852BD 专用的 3 段 Eco 4 RAM 补丁记录：

| Record | RAM Load Address | Size (Bytes) |
|---|---|---|
| 0 | `0x8010f720` | `61,552` |
| 1 | `0x8010e990` | `568` |
| 2 | `0x801084e0` | `2,900` |

1. **固件容器转换**：`scripts/extract-firmware.py` 将上述 3 段记录重打包为紧凑的 `E4RD` 容器（`"E4RD" | le32 count | count * (le32 load, le32 len, u8 data[len])`），存放于 `/lib/firmware/rtl_bt/rtl8852bd_eco4.bin`。
2. **驱动下载路径**：`patches/0001-Bluetooth-btrtl-Add-support-for-the-RTL8852BD.patch` 在 `btrtl_setup_rtl8723b()` 遇到 `8852BD` 且常规解析返回 `-ENODATA` / `-EINVAL` 时转入 `rtl_download_eco4()`：
   - 对每条记录先通过 Vendor 命令 `0xfc62` 将目标加载地址写入寄存器指针 `0x801200cc`；
   - 再以 252 字节为单位通过 `0xfc20` 顺序下发数据分片（不置最高位 bit 7）；
   - 全部记录发送完毕后，发送单字节 `0x80` 空分片提交补丁并校验运行后的本地版本（从 ROM 的 `0x000b8852` 变为补丁版本 `0x3c91950e`）。
