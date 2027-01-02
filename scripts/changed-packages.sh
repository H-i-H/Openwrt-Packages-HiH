#!/usr/bin/env bash
# 功能：判定哪些软件包需要重新编译。
# 用法：./scripts/changed-packages.sh [<git 引用范围>]
#   无参数时比较 HEAD^ 与 HEAD；可传 main~5..HEAD 之类的范围。
# 输出：需要编译的包目录，每行一个；无输出表示无需编译。
#
# 判定规则：
#   1. 只有核心文件（Makefile、源码、脚本、配置）的变更才算数；
#      说明文档、许可证、CI 配置等变更被忽略。
#   2. build.list 中列出的包才可能参与编译。
#   3. 包目录被删除时不触发编译。
set -euo pipefail
cd "$(dirname "$0")/.."

RANGE="${1:-HEAD^..HEAD}"

# 文档类文件模式，与 sync.sh 保持一致
DOC_PATTERNS=(
  -iname '*.md'
  -o -iname '*.markdown'
  -o -iname 'readme*'
  -o -iname 'license*'
  -o -iname 'copying*'
  -o -iname 'changelog*'
  -o -iname 'authors*'
  -o -iname 'contributors*'
  -o -iname '.gitignore'
  -o -iname '.gitattributes'
)

# 取变更文件列表；首次提交时范围不可用，则视为全部核心包变更
if ! files="$(git diff --name-only "$RANGE" 2>/dev/null)"; then
  files=""
fi

if [ -z "$files" ]; then
  # 无法取得变更列表（如首次提交），退回全量编译
  while read -r pkg; do
    pkg="${pkg%%#*}"; pkg="$(echo "$pkg" | xargs)"
    [ -z "$pkg" ] && continue
    [ -f "$pkg/Makefile" ] && echo "$pkg"
  done < build.list
  exit 0
fi

# 逐文件判断所属包，并排除文档类文件
declare -A need=()
while IFS= read -r f; do
  [ -z "$f" ] && continue
  pkg="${f%%/*}"
  # 只关心仓库根目录下的一级子目录
  case "$f" in */*) ;; *) continue;; esac
  [ -f "$pkg/Makefile" ] || continue

  base="$(basename "$f")"
  is_doc=0
  case "$(printf '%s' "$base" | tr 'A-Z' 'a-z')" in
    *.md|*.markdown|readme*|license*|copying*|changelog*|authors*|contributors*|.gitignore|.gitattributes)
      is_doc=1 ;;
  esac
  case "$f" in */.github/*) is_doc=1 ;; esac

  if [ "$is_doc" -eq 0 ]; then
    need["$pkg"]=1
  fi
done <<< "$files"

# 按 build.list 的顺序输出，只保留确实需要编译的
while read -r pkg; do
  pkg="${pkg%%#*}"; pkg="$(echo "$pkg" | xargs)"
  [ -z "$pkg" ] && continue
  [ -n "${need[$pkg]:-}" ] && echo "$pkg"
done < build.list
