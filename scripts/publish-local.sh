#!/usr/bin/env bash
# 功能：把本地编译产出的软件包签名后发布到 gh-pages
# 用法：./scripts/publish-local.sh [软件包目录]
set -uo pipefail
cd "$(dirname "$0")/.."

REPO_URL="https://github.com/H-i-H/Openwrt-Packages-HiH.git"
PAGES_URL="https://h-i-h.github.io/Openwrt-Packages-HiH"
FP="fe376556ffbd39863d80de05d4b91f03db032b3f9a791a221d739045e44fc0c5"

export APK_BIN="${APK_BIN:-$HOME/openwrt-sdk-25.12.6-x86-64/staging_dir/host/bin/apk}"
[ -x "$APK_BIN" ] || { echo "!! 找不到 apk 工具：$APK_BIN"; exit 1; }

PKGS_DIR="${1:-$HOME/openwrt-sdk-25.12.6-x86-64/bin/packages/x86_64/hih}"
[ -d "$PKGS_DIR" ] || { echo "!! 找不到软件包目录：$PKGS_DIR"; exit 1; }

echo "软件包目录：$PKGS_DIR"
echo "包数量：$(ls -1 "$PKGS_DIR"/*.apk 2>/dev/null | wc -l)"

WORK=/tmp/hih-feed
rm -rf "$WORK"
echo "==== 生成签名软件源 ===="
./scripts/make-feed.sh "$PKGS_DIR" "$WORK" x86_64 keys/hih-key.pem || {
  echo "!! 生成失败"; exit 1; }

PUB=/tmp/ghpages-pub
rm -rf "$PUB"
mkdir -p "$PUB"
cp -a "$WORK/." "$PUB/"

cd "$PUB"
cat > index.md <<MDEOF
# HiH OpenWrt Packages Feed

自建 OpenWrt 软件包仓库的签名软件源。

## 使用方法

OpenWrt 25.12 及以上（apk v3）：

\`\`\`bash
wget -O /etc/apk/keys/hih.pub ${PAGES_URL}/hih-key.pub
echo "${PAGES_URL}/x86_64/packages.adb" >> /etc/apk/repositories
apk update
apk add honk
\`\`\`

## 公钥指纹

\`${FP}\`

## 项目主页

https://github.com/H-i-H/Openwrt-Packages-HiH
MDEOF

touch .nojekyll

echo ""
echo "==== 待发布内容 ===="
ls -la
du -sh .

echo ""
echo "==== 推送到 gh-pages ===="
git init -q
git checkout -q --orphan gh-pages
git add -A
git config user.name "H-i-H"
git config user.email "H-i-H@users.noreply.github.com"
git commit -q -m "发布签名软件源（x86_64，$(ls -1 x86_64/*.apk 2>/dev/null | wc -l) 个包）"
git remote add origin "$REPO_URL"
git push -f origin gh-pages 2>&1 | tail -3

echo ""
echo "==== 完成 ===="
echo "设备端配置："
echo "  wget -O /etc/apk/keys/hih.pub ${PAGES_URL}/hih-key.pub"
echo "  echo \"${PAGES_URL}/x86_64/packages.adb\" >> /etc/apk/repositories"
echo "  apk update && apk add honk"
