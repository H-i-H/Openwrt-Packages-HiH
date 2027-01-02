#!/bin/sh
# Build honk-core for one OpenWrt architecture. Called from Build/Compile in the
# package Makefile, so every input arrives as an environment variable:
#
#   HONK_SRC            build directory holding the checked out sources
#   HONK_VERSION        package version (0.1.0_beta8)
#   HONK_GIT_TAG        upstream release tag the sources come from
#                       (v0.1.0-beta.8); honk's build script embeds this
#   HONK_ARCH_PACKAGES  arch_packages of the target, e.g. aarch64_cortex-a76
#   OPENWRT_CC          OpenWrt cross gcc (TARGET_CROSS + gcc)
#   OPENWRT_CXX         OpenWrt cross g++
#
# The binary has the full feature set: the crate defaults (clash-api, jemalloc,
# rprx) plus ebpf and native-ui. native-ui embeds the doona dashboard pinned in
# .github/ci/pins.env; ci/fetch-doona.sh downloads that release archive and
# verifies its SHA-256, so the frontend is never compiled here.
#
# Cargo, rustc and rustup have to be on PATH, with the toolchains pinned in
# rust-toolchain.toml and crates/honk-ebpf/rust-toolchain.toml installed, plus
# the prebuilt bpf-linker. The environment is prepared by the workflow.
set -eu

cd "${HONK_SRC:?HONK_SRC is not set}"

version="${HONK_VERSION:?HONK_VERSION is not set}"
tag="${HONK_GIT_TAG:?HONK_GIT_TAG is not set}"
cc="${OPENWRT_CC:?OPENWRT_CC is not set}"
cxx="${OPENWRT_CXX:?OPENWRT_CXX is not set}"

case "${HONK_ARCH_PACKAGES:?HONK_ARCH_PACKAGES is not set}" in
  x86_64)   target=x86_64-unknown-linux-musl ;;
  aarch64*) target=aarch64-unknown-linux-musl ;;
  *)
    echo "honk: unsupported OpenWrt architecture '${HONK_ARCH_PACKAGES}'" >&2
    exit 1
    ;;
esac

# OpenWrt's build system exports flags for autotools style packages; the Rust
# crates and CMake derive their own flags from the compiler wrappers below
# OpenWrt's build system injects CARGO_* / RUST* variables through the package
# Makefile. They are meant for OpenWrt's own Rust packages and make cargo resolve
# this workspace differently (it then rejects `default-features = false` on
# inherited workspace dependencies). Clear them all and let rustup's toolchain
# from rust-toolchain.toml drive the build.
unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS RUSTFLAGS CARGO_ENCODED_RUSTFLAGS
unset RUSTC RUSTDOC CARGO_BUILD_TARGET CARGO_TARGET_DIR CARGO_HOME
unset CARGO_BUILD_RUSTFLAGS CARGO_BUILD_RUSTC_WRAPPER RUSTC_WRAPPER
unset CARGO_NET_OFFLINE CARGO_NET_GIT_FETCH_WITH_CLI
for _v in $(env | sed -n 's/^\(CARGO_[A-Za-z0-9_]*\|RUST[A-Za-z0-9_]*\)=.*/\1/p'); do
  unset "$_v"
done

# OpenWrt's host toolchain (feeds/packages/lang/rust) installs its own cargo into
# staging_dir/<target>/host/bin, and the package Makefile puts that directory first
# on PATH. Its cargo (1.96.0) rejects `default-features = false` on inherited
# workspace dependencies, which this workspace uses. Prepend rustup's bin directory
# so the toolchain pinned in rust-toolchain.toml is the one that builds honk-core.
RUSTUP_BIN="$(dirname "$(command -v rustup 2>/dev/null || echo "$HOME/.cargo/bin/rustup")")"
if [ -x "${RUSTUP_BIN}/cargo" ]; then
  PATH="${RUSTUP_BIN}:${PATH}"
  export PATH
fi
echo "honk: using cargo $(cargo --version 2>&1) from $(command -v cargo 2>&1)"


echo "honk: building ${version} from tag ${tag} for ${HONK_ARCH_PACKAGES} (${target})"
echo "honk: C compiler ${cc}"
echo "honk: C++ compiler ${cxx}"

# ---------------------------------------------------------------------------
# 1. Compiler wrappers
#
# CMake injects clang style target flags into boring-sys' compile rules
# (CMAKE_*_COMPILER_TARGET) and GCC rejects them. This is upstream's ci/zigcc
# trick, except that the real compiler is the OpenWrt one: the toolchain
# already targets the right triple, so those flags are simply dropped. The
# Cortex-A53 errata options are kept, GCC understands them.
# ---------------------------------------------------------------------------
BIN_DIR="${HONK_SRC}/.ccwrap"
mkdir -p "${BIN_DIR}"
cat > "${BIN_DIR}/openwrt-cc" <<'WRAPPER'
#!/bin/sh
# OpenWrt 交叉编译器包装：剥离 clang 风格的 target 参数，并把 -lstdc++
# 替换为 OpenWrt musl 版 libstdc++ 的完整路径。
case "${0##*/}" in
  *cxx*) cc="${OPENWRT_CXX}" ;;
  *)     cc="${OPENWRT_CC}" ;;
esac
if [ -z "${cc}" ]; then
  echo "${0##*/}: OPENWRT_CC / OPENWRT_CXX is not set" >&2
  exit 1
fi

skip_next=0
args=""
for arg in "$@"; do
  if [ "${skip_next}" = 1 ]; then
    skip_next=0
    continue
  fi
  case "${arg}" in
    --target=*) ;;
    -target|--target) skip_next=1 ;;
    -lstdc++)
      if [ -n "${HIH_LIBSTDCPP_DIR:-}" ] && [ -f "${HIH_LIBSTDCPP_DIR}/libstdc++.so.6" ]; then
        args="${args} ${HIH_LIBSTDCPP_DIR}/libstdc++.so.6"
        echo "openwrt-cc: replaced -lstdc++ with musl libstdc++" >&2
      else
        args="${args} ${arg}"
      fi
      ;;
    *)
      args="${args} ${arg}"
      ;;
  esac
done

extra=""
if [ -n "${HIH_LIBSTDCPP_DIR:-}" ]; then
  extra="-B${HIH_LIBSTDCPP_DIR} -L${HIH_LIBSTDCPP_DIR}"
fi

# 用 eval 保留参数边界：链接参数中含 --version-script=<path> 等带 = 的选项，
# 直接 unquoted 展开会被 shell 分词破坏。
eval exec \"\${cc}\" ${extra} ${args}
WRAPPER
chmod +x "${BIN_DIR}/openwrt-cc"
ln -sf openwrt-cc "${BIN_DIR}/openwrt-cxx"

# 让链接器优先使用 OpenWrt 工具链的 musl 版 libstdc++，而不是宿主机的 glibc 版。
# OpenWrt 的 musl 工具链提供 libstdc++.so / libstdc++.a，其符号与 musl 匹配；
# 宿主机的 /usr/lib/gcc/x86_64-linux-gnu/*/libstdc++.a 依赖 glibc 符号
# （__isoc23_strtoul、__sprintf_chk、__libc_single_threaded），链接必然失败。
# OPENWRT_CC 是裸命令名（x86_64-openwrt-linux-musl-gcc），必须先用 command -v
# 解析出绝对路径，否则 dirname 得到 "."，找不到工具链的 libstdc++。
cc_abs="$(command -v "${cc}" 2>/dev/null || printf '%s' "${cc}")"
TOOLCHAIN_BIN="$(cd "$(dirname "${cc_abs}")" 2>/dev/null && pwd || dirname "${cc_abs}")"
TOOLCHAIN_ROOT="$(dirname "${TOOLCHAIN_BIN}")"
LIBSTDCPP_DIR=""
for d in \
  "${TOOLCHAIN_ROOT}/lib" \
  "${TOOLCHAIN_ROOT}/usr/lib" \
  "${TOOLCHAIN_ROOT}/lib64" \
  "${TOOLCHAIN_ROOT}/usr/lib64" \
  "${TOOLCHAIN_BIN}/../lib" \
  "${TOOLCHAIN_BIN}/../usr/lib"; do
  if ls "${d}"/libstdc++.so* >/dev/null 2>&1 || ls "${d}"/libstdc++.a >/dev/null 2>&1; then
    LIBSTDCPP_DIR="$(cd "${d}" && pwd)"
    break
  fi
done
if [ -n "${LIBSTDCPP_DIR}" ]; then
  echo "honk: using OpenWrt libstdc++ from ${LIBSTDCPP_DIR}"
  export HIH_LIBSTDCPP_DIR="${LIBSTDCPP_DIR}"
else
  echo "honk: warning, no OpenWrt libstdc++ found under ${TOOLCHAIN_ROOT}" >&2
  LIBSTDCPP_DIR=""
fi
# 注意：不要导出 LIBRARY_PATH。它会同时影响宿主机目标（x86_64-unknown-linux-gnu）
# 的 build script 链接，使其误用 musl 工具链的库而失败。改为只通过目标的
# RUSTFLAGS -L 参数生效。

target_lower="$(printf '%s' "${target}" | tr '-' '_')"
target_upper="$(printf '%s' "${target}" | tr 'a-z-' 'A-Z_')"

# ---------------------------------------------------------------------------
# 2. bindgen must see the target headers, not the build host's glibc: reuse the
#    include search list of the OpenWrt C++ compiler
# ---------------------------------------------------------------------------
bindgen_args="--target=${target%%-*}-linux-musl"
include_list="$("${cxx}" -E -x c++ -v /dev/null 2>&1 \
  | sed -n '/#include <...> search starts here:/,/End of search list./p' \
  | tail -n +2 | head -n -1 | sed 's/^[[:space:]]*//')"
while IFS= read -r inc; do
  if [ -n "${inc}" ]; then
    bindgen_args="${bindgen_args} -isystem ${inc}"
  fi
done <<EOF
${include_list}
EOF

# ---------------------------------------------------------------------------
# 3. The embedded dashboard (native-ui). build.rs refuses to build without an
#    absolute HONK_DOONA_DIR; ci/fetch-doona.sh downloads the doona release
#    pinned in .github/ci/pins.env, verifies its SHA-256 and prints the
#    extracted directory. The archive ships the built frontend, so nothing is
#    compiled here.
# ---------------------------------------------------------------------------
if [ ! -f "ci/fetch-doona.sh" ]; then
  echo "honk: ci/fetch-doona.sh is missing, native-ui cannot be built" >&2
  exit 1
fi
HONK_DOONA_DIR="$(bash ci/fetch-doona.sh "${HONK_SRC}/.doona")"
export HONK_DOONA_DIR
if [ ! -f "${HONK_DOONA_DIR}/index.html" ]; then
  echo "honk: ${HONK_DOONA_DIR} has no index.html" >&2
  exit 1
fi
echo "honk: embedding the doona UI from ${HONK_DOONA_DIR}"

# ---------------------------------------------------------------------------
# 4. honk-core. The ebpf feature makes build.rs build the eBPF object with the
#    nightly toolchain pinned in crates/honk-ebpf/rust-toolchain.toml and embed
#    both it and the UI. Link against the OpenWrt musl from the SDK sysroot
#    instead of the musl bundled with Rust, so the binary matches the libc of
#    the device. crt-static is turned off as well: the OpenWrt toolchain has no
#    static unwind library (libgcc_eh.a), so a static libstdc++ cannot be used
#    either and everything is linked dynamically.
# ---------------------------------------------------------------------------
echo "honk: building honk-core"

# Cargo 对最终二进制链接器的选择优先读取 .cargo/config.toml 中的
# [target.<triple>] linker 配置，CARGO_TARGET_*_RUSTFLAGS 里的 -C linker=
# 对 bin crate 的最终链接不生效（rustc 会回退到默认 cc）。这里直接写入
# 构建目录的 .cargo/config.toml，确保链接器是我们的包装脚本。
mkdir -p "${HONK_SRC}/.cargo"
cat > "${HONK_SRC}/.cargo/config.toml" <<CFG
[target.${target}]
linker = "${BIN_DIR}/openwrt-cc"
rustflags = [
  "-C", "link-self-contained=no",
  "-C", "target-feature=-crt-static",
]
CFG
echo "honk: wrote .cargo/config.toml with linker ${BIN_DIR}/openwrt-cc"

# Cargo.toml 的 [profile.release] 设置了 lto = true 与 codegen-units = 1。
# 在 LTO 模式下 rustc 通过链接器插件链接，会忽略 -C linker= 指定的自定义链接器
# 并回退到默认 cc，导致我们的 openwrt-cc 包装脚本从不执行，-lstdc++ 因此解析到
# 宿主机的 glibc 版 libstdc++.a（依赖 __isoc23_strtoul、__sprintf_chk、
# __libc_single_threaded，这些符号在 musl 中不存在）。关闭 LTO 后，
# -C linker= 才会生效，链接器包装脚本才能拦截并修正 libstdc++ 的解析。
export CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
export CARGO_PROFILE_RELEASE_STRIP=symbols
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s

# 内存受限环境下，链接 honk-core 的 rustc 进程约需 2.1 GB 常驻内存。
# 用 -j1 强制单任务编译；内存充足时可提高，可用 HONK_CARGO_JOBS 覆盖。
: "${HONK_CARGO_JOBS:=1}"

env \
  "CC_${target_lower}=${BIN_DIR}/openwrt-cc" \
  "CXX_${target_lower}=${BIN_DIR}/openwrt-cxx" \
  "CARGO_TARGET_${target_upper}_LINKER=${BIN_DIR}/openwrt-cc" \
  "CARGO_TARGET_${target_upper}_RUSTFLAGS=-C linker=${BIN_DIR}/openwrt-cc -C link-self-contained=no -C target-feature=-crt-static -C link-arg=-B${LIBSTDCPP_DIR:-/nonexistent} -C link-arg=-L${LIBSTDCPP_DIR:-/nonexistent} -C link-arg=-l:libstdc++.so.6 -C link-arg=-Wl,-rpath-link,${LIBSTDCPP_DIR:-/nonexistent}" \
  "BINDGEN_EXTRA_CLANG_ARGS=${bindgen_args}" \
  "GITHUB_REF=refs/tags/${tag}" \
  cargo build --release -j"${HONK_CARGO_JOBS}" -p honk-core --features ebpf,native-ui --target "${target}"

binary="target/${target}/release/honk-core"
if [ ! -f "${binary}" ]; then
  echo "honk: ${binary} was not produced" >&2
  exit 1
fi

# The version honk's build script picked up is the release tag, not the git
# fallback it uses when GITHUB_REF is not a tag ref. The binary cannot be
# executed here (it is a musl binary for the target), so look for the string.
if ! grep -aq "${tag}" "${binary}"; then
  echo "honk: ${binary} does not embed the expected version ${tag}" >&2
  exit 1
fi
echo "honk: ${binary} embeds version ${tag}"

# native-ui embeds the asset table with its paths, so index.html must be in the
# binary; a build without the feature (or with an empty HONK_DOONA_DIR) has no
# such string and would silently ship without a dashboard.
if ! grep -aq 'index.html' "${binary}"; then
  echo "honk: ${binary} does not contain the embedded doona UI" >&2
  exit 1
fi
echo "honk: ${binary} contains the embedded doona UI"

# OpenWrt runs its own musl, so the binary has to link against exactly that
if readelf -l "${binary}" | grep -q 'program interpreter'; then
  interpreter="$(readelf -l "${binary}" \
    | sed -n 's/.*program interpreter: *\([^]]*\)\].*/\1/p' | head -n1)"
  echo "honk: dynamic loader ${interpreter}"
  case "${interpreter}" in
    /lib/ld-musl-*) ;;
    *)
      echo "honk: ${interpreter} is not the OpenWrt musl loader" >&2
      exit 1
      ;;
  esac
fi

if readelf -d "${binary}" | grep -q NEEDED; then
  readelf -d "${binary}" | grep NEEDED
  if readelf -d "${binary}" | grep -q 'libsystemd'; then
    echo "honk: honk-core links against libsystemd, which OpenWrt does not have" >&2
    exit 1
  fi
  unexpected="$(readelf -d "${binary}" | grep NEEDED \
    | grep -Ev 'libc\.so|libgcc_s\.so|libstdc\+\+\.so' || true)"
  if [ -n "${unexpected}" ]; then
    echo "honk: honk-core needs libraries besides libc and the C++ runtime:" >&2
    echo "${unexpected}" >&2
    exit 1
  fi
  echo "honk: only libc, the C++ runtime and the compiler runtime are needed"
else
  echo "honk: honk-core is statically linked"
fi

# Hand a stable path to the package Makefile
cp "${binary}" "${HONK_SRC}/honk-core"
