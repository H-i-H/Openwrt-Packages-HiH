<div align="center">

# HiH OpenWrt Packages

自建 OpenWrt 软件包仓库，提供代理、打印、文件共享等常用软件。

</div>

---

## 两种使用方式

| 方式 | 适用场景 |
|---|---|
| **一、编译前加入** | 自己编译 OpenWrt 固件，包直接编进去 |
| **二、编译后安装** | 已有 OpenWrt 设备，用 apk 在线安装 |

---

## 方式一：编译前使用

在 OpenWrt SDK 或源码环境中加入本仓库，软件包会出现在 menuconfig 中。

```bash
cd openwrt-sdk-25.12.6-x86-64

echo "src-git hih https://github.com/H-i-H/Openwrt-Packages-HiH.git" >> feeds.conf.default

./scripts/feeds update hih
./scripts/feeds install -a -p hih

make menuconfig
```

也可以跳过 menuconfig，直接启用单个包：

```bash
echo "CONFIG_PACKAGE_honk=y" >> .config
make defconfig
make package/feeds/hih/honk/compile V=s
```

---

## 方式二：添加软件源直接安装

适用于已刷好 OpenWrt 25.12 及以上（apk v3）的设备。软件源已签名，需先导入公钥。

### 1. 导入公钥

```bash
wget -O /etc/apk/keys/hih.pub \
  https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub
```

### 2. 添加软件源

```bash
echo "https://h-i-h.github.io/Openwrt-Packages-HiH/x86_64/packages.adb" \
  >> /etc/apk/repositories
```

架构按设备选择，支持 x86_64 与 aarch64_generic。

### 3. 安装

```bash
apk update
apk search honk
apk add honk
```

涉及服务的包，安装后按需启用：

```bash
/etc/init.d/honk enable
/etc/init.d/honk start
```

---

## 软件包列表

| 软件包 | 说明 |
|---|---|
| `honk` | eBPF 透明代理引擎，内置面板（路径 /ui） |
| `honk-geodata` | honk 的规则数据 |
| `vmlinux-btf` | honk 的 CO-RE 重定位所需 BTF 数据 |
| `luci-app-openclash` | OpenClash 图形界面 |
| `luci-app-passwall` | PassWall 图形界面 |
| `xray-core` | Xray 核心 |
| `sing-box` | sing-box 核心 |
| `luci-app-socat` | socat 图形界面 |
| `luci-app-quickfile` | QuickFile 文件共享 |
| `cups` | CUPS 打印服务（full / mini / client / bsd） |
| `oaf` / `open-app-filter` | 应用过滤 |
| `tcp-bbr` | BBR 拥塞控制 |
| `luci-theme-7dollar` | 主题 |

完整列表见 [build.list](build.list)。

---

## 自动化

仓库通过 GitHub Actions 实现全流程自动化：

| 工作流 | 触发 | 作用 |
|---|---|---|
| `sync.yml` | 每周一 03:00 UTC | 同步上游源码，仅核心文件变更才触发编译 |
| `build.yml` | push 或手动 | 增量编译变更包，发布为 pre-release |
| `promote.yml` | 编译完成后 | 校验产物，通过则转正式版，失败保持预发布 |
| `publish-feed.yml` | 转正后 | 生成签名软件源并发布到 Pages |

**编译成功才发布正式版**：同步结果先进临时分支，编译通过后才合并到 main；
产物先发布为 pre-release，校验通过才转为正式版。任一环节失败，main 与正式版均保持不变。

详见 [docs/workflows.md](docs/workflows.md)。

---

## 软件源签名

软件源使用 RSA 2048 密钥签名，确保包未被篡改。

- 公钥：[hih-key.pub](https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub)
- 指纹：fe376556ffbd39863d80de05d4b91f03db032b3f9a791a221d739045e44fc0c5

---

## 本地构建

```bash
# 编译某个包
make package/feeds/hih/honk/compile V=s

# 生成签名软件源
export APK_BIN=/path/to/sdk/staging_dir/host/bin/apk
./scripts/make-feed.sh \
  ~/openwrt-sdk-25.12.6-x86-64/bin/packages/x86_64/hih \
  ./feed x86_64 keys/hih-key.pem
```

产出目录：

```
feed/
├── hih-key.pub          公钥
└── x86_64/
    ├── packages.adb     签名索引
    └── *.apk            已签名的软件包
```

---

## 许可

各软件包遵循其上游许可，详见各目录下的 Makefile 与源码。
本仓库的构建脚本与工作流以 GPL-3.0 发布。
