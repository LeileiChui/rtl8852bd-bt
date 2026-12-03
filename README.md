# Realtek RTL8852BD (`0bda:b853`) Bluetooth Support for Gentoo Linux

面向 **Lenovo XiaoXinPro 14GT IPH11（Intel Panther Lake）+ Gentoo 自编译主线内核（Linux 7.4+）** 的 Realtek RTL8852BE/RTL8852BD 组合无线网卡蓝牙模块（USB ID `0bda:b853`，`rom_version=3`）完整修复包，包含原厂固件备份、转换后的 `E4RD` 固件容器、内核 `btrtl` 驱动补丁、自动化安装/升级脚本与故障根因文档。

---

## 快速开始

```bash
# 1) 一键安装固件、对 /usr/src/linux 打补丁、增量编译安装 btrtl.ko.zst 并热加载
sudo ./scripts/install.sh

# 2) 状态检查与审计
./scripts/status.sh
```

内核升级后（切换 `/usr/src/linux` 软链接并配置好新内核后），可直接再次运行 `sudo ./scripts/install.sh`（或在完整编译内核前先应用 `patches/0001-Bluetooth-btrtl-Add-support-for-the-RTL8852BD.patch`）。

---

## 文档

| 文档 | 内容 |
|---|---|
| [`docs/root-cause-analysis.md`](docs/root-cause-analysis.md) | 硬件识别、`rom_version=3` / `eco=4` 固件段缺失、`-ENODATA` 静默失败与 `HCI_SETUP` 隐藏机制全链路源码分析 |
| [`docs/install-and-upgrade.md`](docs/install-and-upgrade.md) | 固件重提取方法、内核升级流程、PipeWire 蓝牙音频配置、2.4GHz Wi-Fi 共存优化与卸载回退 |

---

## 目录结构

```text
rtl8852bd-bt/
├── docs/
│   ├── install-and-upgrade.md      # 安装、内核升级维护、音频与共存配置
│   └── root-cause-analysis.md      # 故障根因与内核源码链路分析
├── firmware/
│   ├── rtl8852bd_mp_chip_new.dat   # 从本机原厂 Windows DriverStore 提取的 BTNIC003 原始固件
│   ├── rtl8852bd_eco4.bin          # 打包后的 E4RD 容器固件（安装至 /lib/firmware/rtl_bt/）
│   └── SHA256SUMS                  # 固件 SHA-256 校验和
├── patches/
│   └── 0001-Bluetooth-btrtl-Add-support-for-the-RTL8852BD.patch
├── scripts/
│   ├── extract-firmware.py         # BTNIC003 (.dat) -> E4RD (.bin) 固件打包脚本
│   ├── install.sh                  # 一键打补丁、增量编译 btrtl 模块、压缩安装与热重载
│   ├── status.sh                   # 蓝牙硬件、模块、固件版本与 BlueZ 状态审计
│   └── uninstall.sh                # 还原内核补丁、移除自定义固件并重编原厂模块
└── src/
    ├── 90-rtl8852bd-wifi-powersave-off.conf  # 可选：关闭 NetworkManager Wi-Fi 省电防断流
    ├── rtl8852bd-coexd                       # 可选：2.4GHz Wi-Fi 与蓝牙共存链路通告守护进程
    └── rtl8852bd-coexd.service               # 可选：rtl8852bd-coexd systemd 单元
```

---

## 致谢与参考

- Eco 4 固件下载序列逆向分析：`mihaits/rtl8852bd-bt-linux`
- 主线 `btrtl` RFC 补丁与共存工具：`Shuvam-Banerji-Seal/rtl8852bd-bt-dkms`
