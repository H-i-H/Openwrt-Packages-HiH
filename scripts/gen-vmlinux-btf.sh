#!/usr/bin/env bash
# 功能：用 SDK 内的内核头文件生成 detached BTF blob，供 vmlinux-btf 包使用。
# 原理与 daeuniverse 的 build-vmlinux-btf 工作流一致：编译 shadow_btf_*.c 桩单元，
# 使其包含关键内核头文件并生成与目标内核一致的结构体布局，再用 pahole 将 DWARF
# 转换为 .BTF 数据。无需编译内核。
# 用法：./scripts/gen-vmlinux-btf.sh [SDK目录] [输出目录]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK_DIR="${1:-$HOME/openwrt-sdk-25.12.6-x86-64}"
OUT_DIR="${2:-$REPO_ROOT/dist/vmlinux-btf}"
SRC_DIR="$REPO_ROOT/scripts/vmlinux-btf"

cd "$SDK_DIR"

# ---------- 1. 定位内核构建树 ----------
# 条件：目录名形如 linux-6.x.y，且含 Module.symvers 与 Makefile，
# 以此排除 linux-firmware-* 等无关目录
kdir=""
while IFS= read -r d; do
  [ -z "$d" ] && continue
  if [ -f "$d/Module.symvers" ] && [ -f "$d/Makefile" ]; then
    kdir="$SDK_DIR/$d"
    break
  fi
done < <(find build_dir/target-* -maxdepth 2 -type d -name 'linux-[0-9]*' 2>/dev/null)

if [ -z "$kdir" ]; then
  echo "错误：未找到内核构建树（需含 Module.symvers 与 Makefile）" >&2
  exit 1
fi
echo "==> 内核构建树：$kdir"

# ---------- 2. 读取内核版本与 release ----------
kver=""
if [ -f "$kdir/Makefile" ]; then
  kver="$(sed -n \
    -e 's/^VERSION *= *//p' \
    -e 's/^PATCHLEVEL *= *//p' \
    -e 's/^SUBLEVEL *= *//p' \
    "$kdir/Makefile" | paste -sd.)"
fi
[ -z "$kver" ] && kver="$(basename "$kdir" | sed 's/^linux-//')"

krel=""
for f in "$kdir/include/config/kernel.release" "$kdir/include/generated/utsrelease.h"; do
  if [ -f "$f" ]; then
    krel="$(tr -d '"' < "$f" | sed -n 's/^#define UTS_RELEASE *//p' | head -n1)"
    [ -z "$krel" ] && krel="$(head -n1 "$f" | tr -d '"')"
    [ -n "$krel" ] && break
  fi
done
[ -z "$krel" ] && krel="$kver"
echo "==> 内核版本：$kver    release：$krel"

# ---------- 3. 交叉工具链 ----------
cross="$(find "$SDK_DIR"/staging_dir/toolchain-*/bin -maxdepth 1 -name '*-openwrt-linux-gcc' 2>/dev/null | head -n1)"
if [ -z "$cross" ]; then
  echo "错误：未找到交叉编译器" >&2
  exit 1
fi
cc="$cross"
bindir="$(dirname "$cc")"
prefix="$(basename "$cc")"
prefix="${prefix%gcc}"
echo "==> 交叉编译器：$cc"

command -v pahole >/dev/null 2>&1 || { echo "错误：缺少 pahole，请安装 dwarves" >&2; exit 1; }
echo "==> pahole：$(pahole --version)"

mkdir -p "$OUT_DIR"

# ---------- 4. 编译 shadow_btf 桩单元 ----------
# 头文件搜索路径取自 OpenWrt 内核构建树
kcflags=(
  -O2 -g -fno-strict-aliasing -fno-common -fshort-wchar -fno-PIE
  -std=gnu11
  -I"$kdir/arch/x86/include"
  -I"$kdir/arch/x86/include/generated"
  -I"$kdir/include"
  -I"$kdir/arch/x86/include/uapi"
  -I"$kdir/arch/x86/include/generated/uapi"
  -I"$kdir/include/uapi"
  -I"$kdir/include/generated/uapi"
  -include "$kdir/include/linux/kconfig.h"
  -D__KERNEL__
  -DKBUILD_MODNAME='"shadow_btf"'
  -Wno-unused
  -Wno-error
  -w
)

echo "==> 编译 shadow_btf 桩单元"
objs=()
for unit in core modules private; do
  src="$SRC_DIR/shadow_btf_${unit}.c"
  obj="$OUT_DIR/shadow_btf_${unit}.o"
  [ -f "$src" ] || { echo "    缺少 $src，跳过"; continue; }
  if "$cc" "${kcflags[@]}" -c "$src" -o "$obj" 2>"$OUT_DIR/shadow_btf_${unit}.err"; then
    echo "    成功：shadow_btf_${unit}.c"
    objs+=("$obj")
  else
    echo "    失败：shadow_btf_${unit}.c"
    sed -n '1,15p' "$OUT_DIR/shadow_btf_${unit}.err" || true
  fi
done

if [ "${#objs[@]}" -eq 0 ]; then
  echo "错误：没有成功编译的桩单元" >&2
  exit 1
fi

# ---------- 5. 合并并生成 BTF ----------
echo "==> 合并目标文件"
"$bindir/${prefix}ld" -r -o "$OUT_DIR/shadow_btf.o" "${objs[@]}"
if ! "$bindir/${prefix}readelf" -S "$OUT_DIR/shadow_btf.o" | grep -q '\.debug_info'; then
  echo "错误：合并后的目标文件缺少 .debug_info 段，pahole 无法转换" >&2
  exit 1
fi
ls -lh "$OUT_DIR/shadow_btf.o"

echo "==> 用 pahole 生成 detached BTF blob"
pahole --btf_encode_detached="$OUT_DIR/vmlinux" "$OUT_DIR/shadow_btf.o"

# ---------- 6. 校验 ----------
echo "==> 校验"
if [ ! -s "$OUT_DIR/vmlinux" ]; then
  echo "错误：$OUT_DIR/vmlinux 为空" >&2
  exit 1
fi
magic="$(od -An -tx1 -N2 "$OUT_DIR/vmlinux" | tr -d ' \n')"
if [ "$magic" != "9feb" ]; then
  echo "错误：$OUT_DIR/vmlinux 不是 BTF blob（magic=$magic）" >&2
  exit 1
fi
ls -lh "$OUT_DIR/vmlinux"

# ---------- 7. 记录元数据 ----------
printf '%s\n' "$kver" > "$OUT_DIR/kernel-version"
printf '%s\n' "$krel" > "$OUT_DIR/kernel-release"

echo "==> 完成"
echo "    BTF blob：$OUT_DIR/vmlinux"
echo "    内核版本：$kver"
echo "    内核 release：$krel"
