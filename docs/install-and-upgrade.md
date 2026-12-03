# 安装、内核升级与外围配置指南

## 1. 一键安装与内核升级维护

### 1.1 当前运行内核直接安装

```bash
sudo ./scripts/install.sh
```

脚本会自动完成：
1. 安装 `firmware/rtl8852bd_eco4.bin` 至 `/lib/firmware/rtl_bt/rtl8852bd_eco4.bin`；
2. 同步补丁至 `/usr/src/patches/rtl8852bd-bt.patch`；
3. 检查 `/usr/src/linux/drivers/bluetooth/btrtl.c` 是否已打补丁，未打则自动应用；
4. 仅增量编译 `drivers/bluetooth`，按内核 `.config` 自动使用 `zstd` 压缩安装 `btrtl.ko.zst` 并更新 `depmod`；
5. 若目标内核即为当前运行内核，自动热重载 `btusb` / `btrtl` 并输出固件启动日志。

### 1.2 升级新内核时的工作流

升级内核源码（例如切换 `/usr/src/linux` 至新版主线内核）时有两种方式：

- **方式 A（在编译完整内核前打补丁，推荐）**：
  ```bash
  cd /usr/src/linux
  sudo patch -p1 < /usr/src/patches/rtl8852bd-bt.patch
  # 随后按常规流程 make -j$(nproc) && make modules_install && make install
  ```
  由于 `/lib/firmware/rtl_bt/rtl8852bd_eco4.bin` 已持久化在根文件系统中（且不受 `sys-kernel/linux-firmware` 升级覆盖影响），新内核启动后蓝牙即直接可用。

- **方式 B（新内核已编译安装后补打模块）**：
  ```bash
  # 可通过 KERNEL_DIR 指定任意内核源码树，默认 /usr/src/linux
  sudo KERNEL_DIR=/usr/src/linux ./scripts/install.sh
  ```

---

## 2. 从原厂分区或驱动包重新提取固件

仓库 `firmware/` 目录已内置提取并校验好的 `rtl8852bd_mp_chip_new.dat` 与 `rtl8852bd_eco4.bin`。若日后更新了 Windows 蓝牙驱动并希望重新提取：

```bash
mkdir -p .tmp
# 从本机原厂 Windows NTFS 分区只读流式提取（无需挂载分区）
sudo 7z e -so /dev/nvme1n1p3 \
  'Windows/System32/DriverStore/FileRepository/rtkbtfilter.inf_amd64_*/rtl8852bd_mp_chip_new.dat' \
  > firmware/rtl8852bd_mp_chip_new.dat

# 使用 uv 打包为 E4RD 容器
uv run python scripts/extract-firmware.py \
  firmware/rtl8852bd_mp_chip_new.dat \
  -o firmware/rtl8852bd_eco4.bin

# 更新校验和
(cd firmware && sha256sum rtl8852bd_mp_chip_new.dat rtl8852bd_eco4.bin > SHA256SUMS)
```

---

## 3. Gentoo 用户空间蓝牙配置

### 3.1 PipeWire 蓝牙音频支持（A2DP / HFP / BLE Audio）

确保 `/etc/portage/package.use/pipewire` 包含 `bluetooth` USE 标志：

```text
media-video/pipewire sound-server pulseaudio pipewire-alsa dbus bluetooth
```

应用并重启用户态音频服务：

```bash
sudo emerge -1v media-video/pipewire
systemctl --user daemon-reload
systemctl --user restart pipewire pipewire-pulse wireplumber
```

启用后可通过 `bluetoothctl show` 确认控制器已注册 `Audio Source`、`Audio Sink`、`Handsfree` 等 UUID，支持 SBC / SBC-XQ / AAC / aptX / aptX-HD / LDAC / LC3 编解码。

### 3.2 2.4GHz Wi-Fi 与蓝牙共存优化（可选）

若使用 5GHz Wi-Fi 或有线网络，无需任何额外配置。若在 2.4GHz Wi-Fi 高负载下出现蓝牙音频断流或 BLE 键鼠延迟：

1. **关闭 NetworkManager Wi-Fi 省电**：
   ```bash
   sudo install -Dm644 src/90-rtl8852bd-wifi-powersave-off.conf \
     /etc/NetworkManager/conf.d/90-rtl8852bd-wifi-powersave-off.conf
   sudo systemctl reload NetworkManager
   ```
2. **启用 `rtl8852bd-coexd` 链路繁忙通告服务**（向固件发送 `0xfc19` 通告活跃 A2DP/BLE 链路）：
   ```bash
   sudo install -Dm755 src/rtl8852bd-coexd /usr/local/libexec/rtl8852bd-coexd
   sudo install -Dm644 src/rtl8852bd-coexd.service /etc/systemd/system/rtl8852bd-coexd.service
   sudo systemctl daemon-reload
   sudo systemctl enable --now rtl8852bd-coexd.service
   ```

---

## 4. 验收与卸载回滚

### 4.1 状态审计

```bash
./scripts/status.sh
```

正常状态下应看到：
- `dmesg` 包含 `RTL: RTL8852BD: using eco4 patch`、`RTL: fw version 0x3c91950e`、`RTL: RTL8852BD eco4 patch running (attempt 1)`；
- `bluetoothctl show` 显示 `Powered: yes` 及音频 UUID。

### 4.2 卸载与回滚

```bash
sudo ./scripts/uninstall.sh
```
