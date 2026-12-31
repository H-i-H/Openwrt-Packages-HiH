#!/usr/bin/env bash
# 功能：使用 OpenWrt SDK 编译本仓库中的软件包（本地与持续集成共用）。
# 用法：
#   ./scripts/build.sh --target x86/64 --rel 25.12.6            # 按 build.list 编译
#   ./scripts/build.sh --target x86/64 --dirs "tcp-bbr cups"    # 仅编译指定目录
#   ./scripts/build.sh --target x86/64 --dirs ALL               # 编译全部
# 产物目录：dist/<board>-<subtarget>/；SDK 目录：~/openwrt-sdk-<rel>-<board>-<subtarget>
#
# 重要：源配置必须取自 SDK 自带的 feeds.conf.default（含 ^提交号 版本锁定），
# 不得自行写死源地址，否则源与 SDK 失配，将导致开发头文件缺失等一系列编译失败。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

REL="${REL:-25.12.6}"
TARGET="${TARGET:-x86/64}"
DIRS="${DIRS:-}"
EXPLICIT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET="$2"; shift 2 ;;
    --rel)    REL="$2";    shift 2 ;;
    --dirs)   DIRS="$2"
              if [ -n "$DIRS" ] && [ "$DIRS" != "ALL" ]; then EXPLICIT=1; fi
              shift 2 ;;
    *) echo "错误：未知参数 $1" >&2; exit 1 ;;
  esac
done

BOARD="${TARGET%%/*}"
SUB="${TARGET##*/}"
OUT_DIR="$REPO_ROOT/dist/${BOARD}-${SUB}"
SDK_DIR="${SDK_DIR:-$HOME/openwrt-sdk-${REL}-${BOARD}-${SUB}}"
echo "==> 目标平台 $TARGET    SDK 版本 $REL"
echo "==> SDK 目录 $SDK_DIR"

# ---------- 1. 下载并解压 SDK ----------
if [ ! -x "$SDK_DIR/scripts/feeds" ]; then
  base="https://downloads.openwrt.org/releases/${REL}/targets/${BOARD}/${SUB}"
  echo "==> 查询 $base/"
  file="$(curl -fsSL "$base/" | grep -oE 'openwrt-sdk-[^"<>]+\.tar\.(zst|xz)' | head -n1 || true)"
  if [ -z "$file" ]; then
    echo "错误：未找到 SDK，请核对 --rel 与 --target（参见 downloads.openwrt.org/releases/）" >&2
    exit 1
  fi
  echo "==> 下载 $file"
  mkdir -p "$SDK_DIR"
  curl -fL --retry 3 -o "$SDK_DIR/sdk.tar" "$base/$file"
  case "$file" in
    *.tar.zst) tar --zstd -xf "$SDK_DIR/sdk.tar" -C "$SDK_DIR" --strip-components=1 ;;
    *.tar.xz)  tar -xJ   -f "$SDK_DIR/sdk.tar" -C "$SDK_DIR" --strip-components=1 ;;
  esac
  rm -f "$SDK_DIR/sdk.tar"
fi

cd "$SDK_DIR"

# ---------- 2. 配置 feeds：沿用 SDK 自带版本锁定，仅追加本仓库 ----------
if [ -f feeds.conf.default ]; then
  cp feeds.conf.default feeds.conf
else
  echo "错误：SDK 内缺少 feeds.conf.default，源配置无法确定" >&2
  exit 1
fi
grep -q "^src-link hih " feeds.conf || echo "src-link hih $REPO_ROOT" >> feeds.conf
echo "==> feeds.conf："
sed 's/^/    /' feeds.conf

./scripts/feeds update -a
./scripts/feeds install -f -a -p packages
./scripts/feeds install -f -a -p luci
./scripts/feeds install -f -a -p hih

# ---------- 3. 准备 po2lmo（LuCI 翻译编译工具） ----------
HOSTPKG_BIN="staging_dir/hostpkg/bin"
if [ ! -x "$HOSTPKG_BIN/po2lmo" ]; then
  src=""
  for c in "$REPO_ROOT/luci-app-openclash/tools/po2lmo" \
           "feeds/luci/luci-base/src/po2lmo" \
           "feeds/luci/modules/luci-base/src/po2lmo"; do
    if [ -f "$c/po2lmo.c" ]; then src="$c"; break; fi
  done
  if [ -n "$src" ]; then
    echo "==> 编译 po2lmo（来源 $src）"
    mkdir -p "$HOSTPKG_BIN"
    make -C "$src" >/dev/null
    install -m 0755 "$src/po2lmo" "$HOSTPKG_BIN/po2lmo"
  else
    echo "提示：未找到 po2lmo 源码。若出现 po2lmo: not found，请参照文档处理。"
  fi
fi

# ---------- 4. 确定编译对象并生成 .config ----------
if [ "$EXPLICIT" -eq 0 ]; then
  if [ -s "$REPO_ROOT/build.list" ]; then
    DIRS="$(grep -vE '^[[:space:]]*(#|$)' "$REPO_ROOT/build.list")"
  else
    DIRS="$(for d in "$REPO_ROOT"/*/; do
              n="$(basename "$d")"
              [ -f "$REPO_ROOT/$n/Makefile" ] && echo "$n"
            done)"
  fi
fi
echo "==> 计划编译：$(echo $DIRS)"

{
  echo "CONFIG_TARGET_${BOARD//-/_}=y"
  echo "CONFIG_TARGET_${BOARD//-/_}_${SUB//-/_}=y"
  echo "# CONFIG_JSON_CYCLONEDX_SBOM is not set"
} > .config

NAMES=""
for d in $DIRS; do
  mf=""
  if [ -d "$REPO_ROOT/$d" ]; then
    mf="$(find "$REPO_ROOT/$d" -maxdepth 1 -name Makefile | head -n1)"
    if [ -z "$mf" ]; then
      echo "提示：跳过 $d（目录内无 Makefile，请先执行 sync.sh 并核对 build.list）"
      continue
    fi
  fi
  if [ -n "$mf" ]; then
    defs="$(grep -hoE '^define (KernelPackage|Package)/[A-Za-z0-9_.+-]+' "$mf" || true)"
    while read -r tok; do
      [ -z "$tok" ] && continue
      case "$tok" in
        "define Package/"*)
          n="${tok#define Package/}"
          echo "CONFIG_PACKAGE_$n=y" >> .config
          NAMES="$NAMES $n" ;;
        "define KernelPackage/"*)
          n="${tok#define KernelPackage/}"
          echo "CONFIG_PACKAGE_kmod-$n=y" >> .config
          NAMES="$NAMES kmod-$n" ;;
      esac
    done <<< "$defs"
  else
    echo "CONFIG_PACKAGE_$d=y" >> .config
    NAMES="$NAMES $d"
  fi
done

make defconfig

# ---------- 5. 编译 ----------
FAILED=""
for d in $DIRS; do
  if [ -d "$REPO_ROOT/$d" ]; then
    target="package/feeds/hih/$d"
  else
    case "$d" in
      kmod-*) target="package/kernel/linux" ;;
      *) echo "错误：未找到目录 $d，跳过"; FAILED="$FAILED $d"; continue ;;
    esac
  fi
  echo "==> 编译 $d（$target/compile）"
  if ! make "$target/compile" -j"$(nproc)" V=s; then
    echo "错误：$d 编译失败"
    FAILED="$FAILED $d"
  fi
done

# ---------- 6. 收集构建产物 ----------
rm -rf "$OUT_DIR"; mkdir -p "$OUT_DIR"
echo "==> 正在收集产物"
# 仅收集两类：hih feed 目录（普通包/LuCI 包/翻译包）与本仓库的内核模块
# 注意：不得扫描 bin/packages/x86_64/packages 等官方源目录，否则会混入无关产物
if [ -d "bin/packages/${ARCH:-x86_64}/hih" ]; then
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    cp -f "$f" "$OUT_DIR/" && echo "    + $(basename "$f")"
  done < <(find "bin/packages/${ARCH:-x86_64}/hih" -maxdepth 1 -type f -name "*.apk" 2>/dev/null)
fi
# 内核模块：位于 bin/targets/<board>/<subtarget>/packages/，仅取本仓库产出的 kmod
while IFS= read -r f; do
  [ -z "$f" ] && continue
  b="$(basename "$f")"
  case "$b" in
    kmod-oaf-*|kmod-tcp-bbr-*) cp -f "$f" "$OUT_DIR/" && echo "    + $b" ;;
  esac
done < <(find "bin/targets" -type f -name "*.apk" 2>/dev/null)
# 兜底：按软件包名在整个 bin 下查找
for n in $NAMES; do
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    cp -f "$f" "$OUT_DIR/" 2>/dev/null && echo "    + $(basename "$f")"
  done < <(find bin -type f -name "${n}-*.apk" 2>/dev/null)
done
if [ -z "$(ls -A "$OUT_DIR" 2>/dev/null)" ]; then
  echo "提示：未匹配到产物，bin 下现有 apk 如下（前 10 个）："
  find bin -type f -name "*.apk" 2>/dev/null | head -10
fi

{
  echo "构建时间：$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "目标平台：$TARGET（OpenWrt $REL）"
  echo "软件包清单："
  ls -1 "$OUT_DIR" | sed 's/^/  /'
} > "$OUT_DIR/manifest.txt"

echo "==> 产物目录：$OUT_DIR"
ls -lh "$OUT_DIR"

if [ -n "$FAILED" ]; then
  echo "错误：以下目录编译失败：$FAILED" >&2
  exit 1
fi
