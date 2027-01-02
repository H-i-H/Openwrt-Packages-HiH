#!/usr/bin/env bash
# 功能：把编译产出的 apk 包组织成可直接使用的签名软件源。
#
# 用法：
#   ./scripts/make-feed.sh <包目录> <输出目录> <架构> <私钥>
#   例：./scripts/make-feed.sh ~/openwrt-sdk-.../bin/packages/x86_64/hih ./feed x86_64 keys/hih-key.pem
#
# 产出：
#   <输出目录>/<架构>/*.apk          已重签名的软件包
#   <输出目录>/<架构>/packages.adb   已签名的索引
#   <输出目录>/hih-key.pub           公钥，设备端导入后即可安装
#
# 设备端使用（OpenWrt 25.12 及以上，apk v3）：
#   wget -O /etc/apk/keys/hih.pub https://<源地址>/hih-key.pub
#   echo "https://<源地址>/<架构>/packages.adb" >> /etc/apk/repositories
#   apk update && apk add <包名>
set -euo pipefail

PKG_DIR="${1:?用法：make-feed.sh <包目录> <输出目录> <架构> <私钥>}"
OUT_DIR="${2:?缺少输出目录}"
ARCH="${3:?缺少架构，例如 x86_64}"
KEY="${4:?缺少私钥路径}"

APK="${APK_BIN:-apk}"

# 转为绝对路径：mkndx 与 adbsign 在切换目录后执行，相对路径会失效
abs_path() {
  case "$1" in
    /*) printf '%s' "$1" ;;
    *)  printf '%s' "$(cd "$(dirname "$1")" 2>/dev/null && pwd)/$(basename "$1")" ;;
  esac
}
KEY="$(abs_path "$KEY")"
PKG_DIR="$(abs_path "$PKG_DIR")"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
PUBKEY="${KEY%.pem}.pub"

for f in "$APK" "$KEY"; do
  [ -n "$f" ] || continue
done
command -v "$APK" >/dev/null 2>&1 || [ -x "$APK" ] || {
  echo "!! 找不到 apk 命令：$APK（可设 APK_BIN 指定）" >&2; exit 1; }
[ -f "$KEY" ] || { echo "!! 私钥不存在：$KEY" >&2; exit 1; }
[ -f "$PUBKEY" ] || openssl rsa -in "$KEY" -pubout -out "$PUBKEY" 2>/dev/null || {
  echo "!! 无法从私钥导出公钥" >&2; exit 1; }

[ -d "$PKG_DIR" ] || { echo "!! 包目录不存在：$PKG_DIR" >&2; exit 1; }
shopt -s nullglob
pkgs=("$PKG_DIR"/*.apk)
shopt -u nullglob
[ "${#pkgs[@]}" -gt 0 ] || { echo "!! 目录中没有 apk 包：$PKG_DIR" >&2; exit 1; }

FEED_DIR="${OUT_DIR}/${ARCH}"
KEYS_DIR="$(mktemp -d)"
trap 'rm -rf "$KEYS_DIR"' EXIT
cp "$PUBKEY" "${KEYS_DIR}/hih.pub"

rm -rf "$FEED_DIR"
mkdir -p "$FEED_DIR"

echo "软件包数量：${#pkgs[@]}"
for p in "${pkgs[@]}"; do
  cp -a "$p" "$FEED_DIR/"
done

echo ""
echo "重签所有软件包 ..."
fail=0
for p in "$FEED_DIR"/*.apk; do
  if ! "$APK" --allow-untrusted adbsign --sign-key "$KEY" "$p" >/dev/null 2>&1; then
    echo "  !! $(basename "$p") 重签失败"
    fail=$((fail+1))
  fi
done
[ "$fail" -eq 0 ] || { echo "!! 有 $fail 个包重签失败" >&2; exit 1; }
echo "  已重签 ${#pkgs[@]} 个包"

echo ""
echo "生成签名索引 ..."
( cd "$FEED_DIR" && "$APK" --keys-dir "$KEYS_DIR" mkndx \
    --output packages.adb \
    --sign-key "$KEY" \
    --description "HiH OpenWrt Packages" \
    ./*.apk )

echo ""
echo "验证签名 ..."
"$APK" --keys-dir "$KEYS_DIR" verify "$FEED_DIR/packages.adb"

ok=0; bad=0
for p in "$FEED_DIR"/*.apk; do
  if "$APK" --keys-dir "$KEYS_DIR" verify "$p" >/dev/null 2>&1; then
    ok=$((ok+1))
  else
    echo "  !! $(basename "$p") 验证失败"
    bad=$((bad+1))
  fi
done
echo "  包验证通过：${ok} 个，失败：${bad} 个"
[ "$bad" -eq 0 ] || { echo "!! 有 $bad 个包验证失败" >&2; exit 1; }

cp -a "$PUBKEY" "${OUT_DIR}/hih-key.pub"

echo ""
echo "==== 软件源已生成 ===="
ls -lh "$FEED_DIR" | head -5
echo "..."
echo "共 $(ls "$FEED_DIR"/*.apk | wc -l) 个软件包"
ls -lh "${OUT_DIR}/hih-key.pub"
echo ""
echo "设备端配置："
echo "  wget -O /etc/apk/keys/hih.pub https://<源地址>/hih-key.pub"
echo "  echo \"https://<源地址>/${ARCH}/packages.adb\" >> /etc/apk/repositories"
echo "  apk update && apk add <包名>"
