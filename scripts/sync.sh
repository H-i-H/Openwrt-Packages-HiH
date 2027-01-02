#!/usr/bin/env bash
# 功能：同步上游源码，将软件包目录展开至仓库根目录，并输出内容发生变化的目录。
# 本地用法：./scripts/sync.sh，随后由使用者执行 git add、git commit、git push。
# 持续集成用法：./scripts/sync.sh --ci，向 $GITHUB_OUTPUT 写入 changed=<以空格分隔的目录列表>。
set -euo pipefail
cd "$(dirname "$0")/.."

CI=0
[ "${1:-}" = "--ci" ] && CI=1

LOCK=versions.lock   # 各上游仓库锁定的提交版本记录
MAN=manifest.sha     # 各软件包目录的内容校验值记录
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
touch "$LOCK" "$MAN"

python3 - <<'PY' > "$TMP/groups.txt"
import json
for g, v in json.load(open('sources.json'))['sources'].items():
    print(g, v['repo'], ' '.join(v.get('only', [])) or '-')
PY

while read -r grp repo only; do
  new="$(git ls-remote "$repo" HEAD | cut -f1 || true)"
  old="$(python3 -c "
import json
try: print(json.load(open('versions.lock')).get('$grp',{}).get('commit',''))
except Exception: print('')" || true)"
  if [ -n "$new" ] && [ -n "$old" ] && [ "$old" = "$new" ]; then
    echo "· $grp 无更新"
    continue
  fi
  if [ -z "$new" ]; then
    echo "!! $grp 无法获取上游最新提交，跳过"
    continue
  fi
  echo "↻ $grp  ${old:0:8} -> ${new:0:8}"
  rm -rf "$TMP/$grp"; mkdir -p "$TMP/$grp"
  if ! git clone --quiet --depth 1 "$repo" "$TMP/$grp/src"; then
    echo "!! $grp 克隆失败，跳过"
    continue
  fi

  # 查找软件包目录：Makefile 中包含 include $(TOPDIR)/rules.mk 的目录
  mapfile -t all < <(cd "$TMP/$grp/src" && find . -name Makefile -not -path './.git/*' \
      -exec grep -lF 'include $(TOPDIR)/rules.mk' {} + 2>/dev/null \
      | xargs -n1 dirname | sed 's#^\./##' | sort -u || true)
  if [ "${#all[@]}" -eq 0 ]; then
    echo "!! $grp 未发现任何软件包目录，跳过"
    continue
  fi

  # 仅保留顶层软件包目录（排除软件包内部嵌套的 Makefile，例如 tools/po2lmo）
  tops=()
  for d in "${all[@]}"; do
    inner=0
    for p in "${all[@]}"; do
      [ "$d" = "$p" ] && continue
      case "$d" in "$p"/*) inner=1;; esac
    done
    [ "$inner" -eq 0 ] && tops+=("$d")
  done

  # 按 only 字段过滤：仅保留指定目录（依据完整路径或目录名匹配）
  if [ "$only" != "-" ]; then
    keep=()
    for want in $only; do
      hit=0
      for d in "${tops[@]}"; do
        if [ "$d" = "$want" ] || [ "$(basename "$d")" = "$want" ]; then
          keep+=("$d"); hit=1
        fi
      done
      [ "$hit" -eq 0 ] && echo "!! $grp 中未找到指定目录 $want"
    done
    if [ "${#keep[@]}" -eq 0 ]; then
      echo "!! $grp 过滤结果为空，跳过"
      continue
    fi
    tops=("${keep[@]}")
  fi

  # 删除该上游上一次同步所得的旧目录
  while read -r od; do
    [ -n "$od" ] && rm -rf "./$od"
  done < <(python3 -c "
import json, os
p = 'versions.lock'
if os.path.exists(p) and os.path.getsize(p):
    print('\n'.join(json.load(open(p)).get('$grp',{}).get('dirs',[])))" || true)

  newdirs=()
  for d in "${tops[@]}"; do
    name="$(basename "$d")"
    [ "$d" = "." ] && name="$grp"
    if [ -e "./$name" ]; then
      echo "!! 目录名称冲突：$name（与自建软件包或其它上游仓库重名）"
      exit 1
    fi
    if [ "$d" = "." ]; then
      mkdir -p "./$name"
      cp -a "$TMP/$grp/src/." "./$name/"
      rm -rf "./$name/.git"
    else
      cp -a "$TMP/$grp/src/$d" "./$name"
    fi
    newdirs+=("$name")
    echo "   + $name"
  done

  python3 - "$grp" "$repo" "$new" "${newdirs[@]}" <<'PY'
import json, sys, os
p = 'versions.lock'
data = {}
if os.path.exists(p) and os.path.getsize(p):
    data = json.load(open(p))
data[sys.argv[1]] = {'repo': sys.argv[2], 'commit': sys.argv[3], 'dirs': sys.argv[4:]}
json.dump(data, open(p, 'w'), indent=2, ensure_ascii=False)
PY
done < "$TMP/groups.txt"

# 变更检测：计算每个软件包目录的内容校验值（SHA-256）。
# 只统计核心文件——Makefile、源码、脚本、配置文件；说明类文件（Markdown、
# README、LICENSE、CHANGELOG 等）的变更不触发编译，避免文档更新引起无谓构建。
NEW="$TMP/manifest.sha"
: > "$NEW"
for d in */; do
  d="${d%/}"
  case "$d" in scripts|dist|sdk) continue;; esac
  [ -f "$d/Makefile" ] || continue
  h="$(find "$d" -type f -not -path '*/.git/*' \
        ! -iname '*.md' \
        ! -iname '*.markdown' \
        ! -iname 'readme*' \
        ! -iname 'license*' \
        ! -iname 'copying*' \
        ! -iname 'changelog*' \
        ! -iname 'authors*' \
        ! -iname 'contributors*' \
        ! -iname '.gitignore' \
        ! -iname '.gitattributes' \
        ! -path '*/.github/*' \
        -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
  echo "$h $d" >> "$NEW"
done

changed=""
while read -r h d; do
  [ -z "${d:-}" ] && continue
  oh="$(awk -v d="$d" '$2==d{print $1}' "$MAN" 2>/dev/null || true)"
  if [ "$h" != "$oh" ]; then
    changed="$changed $d"
    echo "★ 已变更：$d"
  fi
done < "$NEW"
cp "$NEW" "$MAN"
changed="${changed# }"

if [ "$CI" -eq 1 ]; then
  echo "changed=$changed" >> "${GITHUB_OUTPUT:?环境变量 GITHUB_OUTPUT 未设置}"
fi
echo ">>> 需要编译的目录：${changed:-（无变化，跳过编译）}"
