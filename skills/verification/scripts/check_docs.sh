#!/usr/bin/env bash
# DOC-LINK: relative links in markdown files that point to a missing file
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# prints "line<TAB>target" for every relative link outside code blocks and inline code
list_links() {
  awk '
    /^[ \t]*(```|~~~)/ {
      fenced = !fenced
      next
    }
    fenced {
      next
    }
    {
      text = $0
      gsub(/`[^`]*`/, "", text)
      while (match(text, /\]\([^)]+\)/)) {
        target = substr(text, RSTART + 2, RLENGTH - 3)
        text = substr(text, RSTART + RLENGTH)
        if (target ~ /^</) {
          sub(/^</, "", target)
          sub(/>.*$/, "", target)
        } else {
          sub(/[ \t]+["\047].*$/, "", target)
        }
        sub(/#.*$/, "", target)
        gsub(/%20/, " ", target)
        if (target != "" && target !~ /^[A-Za-z][A-Za-z0-9+.-]*:/ && target !~ /^\/\//) {
          printf "%d\t%s\n", FNR, target
        }
      }
    }' "$1"
}

main() {
  local root
  local files=()
  local path
  local line
  local target
  local base
  local count=0
  root=$(verify_root "${1:-.}")
  mapfile -t files < <(verify_list_files "$root" '*.md')
  if [ "${#files[@]}" -eq 0 ]; then
    verify_skipped docs "no files"
    return
  fi
  for path in "${files[@]}"; do
    while IFS=$'\t' read -r line target; do
      base="$root/$(dirname "$path")"
      # a leading slash means the project root
      [ "${target#/}" = "$target" ] || base=$root
      if [ ! -e "$base/${target#/}" ]; then
        echo "$path:$line: [DOC-LINK] link target $target does not exist. fix: correct the path, or add the document"
        count=$((count + 1))
      fi
    done < <(list_links "$root/$path")
  done
  verify_summary docs "$count" "${#files[@]} files"
}

main "$@"
