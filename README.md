<div align="center">

<img src="https://raw.githubusercontent.com/openwrt/openwrt/master/include/logo.png" alt="OpenWrt" width="120">

# HiH OpenWrt Packages

**自建 OpenWrt 软件包仓库 · 每周自动同步 · 编译验证通过才发布**

[![Build](https://img.shields.io/github/actions/workflow/status/H-i-H/Openwrt-Packages-HiH/build.yml?branch=main&style=for-the-badge&logo=githubactions&logoColor=white&label=%E7%BC%96%E8%AF%91)](../../actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/H-i-H/Openwrt-Packages-HiH?include_prereleases&sort=semver&style=for-the-badge&logo=github&logoColor=white&label=%E7%89%88%E6%9C%AC&color=2ea44f)](../../releases)
[![Packages](https://img.shields.io/badge/%E8%BD%AF%E4%BB%B6%E5%8C%85-26-blue?style=for-the-badge&logo=openwrt&logoColor=white)](#-软件包列表)
[![License](https://img.shields.io/badge/license-GPL--3.0-orange?style=for-the-badge&logo=gnu&logoColor=white)](#-许可)

[软件源](https://h-i-h.github.io/Openwrt-Packages-HiH) · [发布记录](../../releases) · [工作流说明](docs/workflows.md)

</div>

---

## 📖 简介

本仓库维护一组 OpenWrt 软件包，覆盖代理、打印、文件共享与网络优化等场景。
所有包由 GitHub Actions 自动编译，**产物经签名后发布为软件源**，也可作为 feed 编进固件。

| 特性 | 说明 |
|:---:|---|
| 🔄 **每周同步** | 每周一 03:00 UTC 自动拉取上游源码 |
| 🎯 **增量编译** | 只编译有核心变更的包，未更新的不重复编译 |
| ✅ **验证后发布** | 编译并校验通过才合并主分支、才转正式版 |
| 🔏 **签名软件源** | RSA 2048 签名，设备端导入公钥即可安全安装 |

---

## 🚀 两种使用方式

<table>
<tr><th width="50%">方式一 · 编译前加入</th><th width="50%">方式二 · 编译后安装</th></tr>
<tr><td>自己编译 OpenWrt 固件时使用<br>软件包直接编进固件</td><td>已有 OpenWrt 设备时使用<br>添加软件源，用 apk 在线安装</td></tr>
</table>

---

### 方式一：编译前使用

在 OpenWrt SDK 或源码环境中加入本仓库，软件包会出现在 `make menuconfig` 中。

```bash
cd openwrt-sdk-25.12.6-x86-64

# 添加 feed
echo "src-git hih https://github.com/H-i-H/Openwrt-Packages-HiH.git" >> feeds.conf.default

# 更新并安装
./scripts/feeds update hih
./scripts/feeds install -a -p hih

# 选择软件包（Network 等分类下）
make menuconfig
```

<details>
<summary><b>只想编译单个包？</b></summary>

```bash
echo "CONFIG_PACKAGE_honk=y" >> .config
make defconfig
make package/feeds/hih/honk/compile V=s
```

</details>

---

### 方式二：添加软件源直接安装

> 适用于 **OpenWrt 25.12 及以上**（使用 apk v3）的设备。软件源已签名，需先导入公钥。

**① 导入公钥**

```bash
wget -O /etc/apk/keys/hih.pub \
  https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub
```

**② 添加软件源**

```bash
echo "https://h-i-h.github.io/Openwrt-Packages-HiH/x86_64/packages.adb" >> /etc/apk/repositories
```

<sub>架构按设备选择，支持 <code>x86_64</code> 与 <code>aarch64_generic</code>。</sub>

**③ 安装软件包**

```bash
apk update
apk search honk     # 查找
apk add honk        # 安装
```

<details>
<summary><b>涉及服务的包，安装后需启用</b></summary>

```bash
/etc/init.d/honk enable
/etc/init.d/honk start
```

</details>

---

## 📦 软件包列表

<table>
<tr><th>软件包</th><th>说明</th></tr>
<tr><td><code>honk</code></td><td>eBPF 透明代理引擎，内置 Web 面板（路径 <code>/ui</code>）</td></tr>
<tr><td><code>honk-geodata</code></td><td>honk 的规则数据</td></tr>
<tr><td><code>vmlinux-btf</code></td><td>CO-RE 重定位所需的 BTF 数据</td></tr>
<tr><td><code>luci-app-openclash</code></td><td>OpenClash 图形界面</td></tr>
<tr><td><code>luci-app-passwall</code></td><td>PassWall 图形界面</td></tr>
<tr><td><code>xray-core</code></td><td>Xray 核心</td></tr>
<tr><td><code>sing-box</code></td><td>sing-box 核心</td></tr>
<tr><td><code>luci-app-socat</code></td><td>socat 图形界面</td></tr>
<tr><td><code>luci-app-quickfile</code></td><td>QuickFile 文件共享</td></tr>
<tr><td><code>cups</code></td><td>CUPS 打印服务（full / mini / client / bsd）</td></tr>
<tr><td><code>oaf</code></td><td>应用过滤</td></tr>
<tr><td><code>tcp-bbr</code></td><td>BBR 拥塞控制</td></tr>
<tr><td><code>luci-theme-7dollar</code></td><td>7dollar 主题</td></tr>
</table>

<sub>完整列表见 <a href="build.list"><code>build.list</code></a></sub>

---

## ⚙️ 自动化流程

```
  每周一 03:00 UTC
         │
         ▼
  ┌─────────────┐   仅核心变更   ┌─────────────┐
  │  同步上游    │ ────────────▶ │  增量编译    │
  └─────────────┘  进临时分支    └─────────────┘
         │                              │
         │  无变更                      ▼
         ▼                        pre-release
       跳过                             │
                                       ▼
                                 ┌───────────┐
                                 │  校验产物  │
                                 └───────────┘
                                    │        │
                                 通过│        │失败
                                    ▼        ▼
                            合并 main      丢弃临时分支
                            转正式版       main 保持不变
                            发布软件源
```

| 工作流 | 触发 | 作用 |
|---|---|---|
| `sync.yml` | 每周一 03:00 UTC | 同步上游源码，仅核心文件变更才触发编译 |
| `build.yml` | push / 手动 | 增量编译变更包，发布为 pre-release |
| `promote.yml` | 编译完成后 | 校验产物，通过则转正式版，失败保持预发布 |
| `publish-feed.yml` | 转正后 | 生成签名软件源并发布到 Pages |

> **编译成功才发布正式版** — 同步结果先进临时分支，编译校验通过后才合并 `main`；
> 产物先为 pre-release，校验通过才转正式版。任一环节失败，`main` 与正式版均不变。

详见 [docs/workflows.md](docs/workflows.md)。

---

## 🔏 软件源签名

软件源使用 **RSA 2048** 密钥签名，确保软件包未被篡改。
设备端导入公钥一次后即可正常安装，无需 `--allow-untrusted`。

| 项目 | 值 |
|---|---|
| 公钥 | [hih-key.pub](https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub) |
| 算法 | RSA 2048 |
| 指纹 | `fe376556…44fc0c5` |

---

## 🛠 本地构建

```bash
# 编译某个包
make package/feeds/hih/honk/compile V=s

# 生成签名软件源
export APK_BIN=/path/to/sdk/staging_dir/host/bin/apk
./scripts/make-feed.sh \
  ~/openwrt-sdk-25.12.6-x86-64/bin/packages/x86_64/hih \
  ./feed x86_64 keys/hih-key.pem
```

<details>
<summary><b>产出目录结构</b></summary>

```
feed/
├── hih-key.pub          # 公钥
└── x86_64/
    ├── packages.adb     # 签名索引
    └── *.apk            # 已签名的软件包
```

</details>

---

## 📄 许可

各软件包遵循其上游许可，详见各目录下的 `Makefile` 与源码。
本仓库的构建脚本与工作流以 **GPL-3.0** 发布。

<div align="center">

<sub>如果这个仓库对你有帮助，欢迎点一个 ⭐ Star</sub>

</div>
