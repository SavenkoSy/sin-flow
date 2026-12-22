#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
[ $# -ge 1 ] && [ $# -le 2 ] && [ -d "$1" ] && [ -d "${2:-$1}" ] || { echo "usage: make-apply.sh <learning dir>/<date> [<worktree of the plugin>]" >&2; exit 2; }
day=$(cd "$1" && pwd -P)
date=$(basename "$day")
learning=$(dirname "$day")
worktree=${2:-}
plugin_root=$(cd "${worktree:-${CLAUDE_PLUGIN_ROOT:-$here/../../..}}" && pwd -P)
user_root="${FLOW_HOME:-$HOME/.claude/sin-flow}"
mkdir -p "$user_root"
user_root=$(cd "$user_root" && pwd -P)
apply="$day/apply"
rm -rf "$apply"
mkdir -p "$apply"
sha() { if [ -e "$1" ]; then shasum -a 256 "$1" | cut -d' ' -f1; else echo absent; fi; }
snapshots="$day/base"
merge_base() {
  local snap="$snapshots/$1" target="$2" recorded="$3"
  if [ "$recorded" = absent ] || { [ -z "$recorded" ] && [ ! -e "$target" ]; }; then echo /dev/null; return 0; fi
  if [ -e "$snap" ] && { [ -z "$recorded" ] || [ "$(sha "$snap")" = "$recorded" ]; }; then echo "$snap"; return 0; fi
  if [ -z "$recorded" ] || [ "$(sha "$target")" = "$recorded" ]; then
    mkdir -p "$(dirname "$snap")" && cp -p "$target" "$snap" && echo "$snap"
    return
  fi
  return 1
}
base_record() {
  local root=$1 path=$2
  shift 2
  awk -F'\t' -v r="$root" -v p="$path" '$1 == r && $2 == p { v = $3 } END { if (v != "") print v }' "$@" 2>/dev/null
}

list="$apply/.copies"
: > "$list"
for space in "$day"/*/proposed "$day/merged"; do
  [ -d "$space" ] || continue
  case "$space" in
    "$day/merged") stage=merged ;;
    *) stage=$(basename "$(dirname "$space")") ;;
  esac
  [ "$stage" = apply ] && continue
  for root in plugin user home; do
    [ -d "$space/$root" ] || continue
    (cd "$space/$root" && find . -type f | sed 's#^\./##') | while IFS= read -r path; do
      printf '%s\t%s\t%s\t%s\n' "$root" "$path" "$stage" "$space/$root/$path"
    done
  done
done | sort -t$'\t' -k1,1 -k2,2 -k3,3 > "$list"

printf 'layer\troot\tpath\ttarget\tsha256\tproposed\tstages\n' > "$apply/targets.tsv"
: > "$apply/patches.diff"
cut -f1,2 "$list" | uniq | while IFS=$'\t' read -r root path; do
  case "$root" in
    plugin) target="$plugin_root/$path"; layer=plugin ;;
    home) target="$HOME/$path"; layer=author ;;
    *) target="$user_root/$path"; layer=user ;;
  esac
  case "$root/$path" in user/profiles/*) layer=profile ;; esac
  stages=$(awk -F'\t' -v r="$root" -v p="$path" '$1 == r && $2 == p { printf "%s%s", sep, $3; sep = "," }' "$list")
  [ "$stages" = merged ] && { echo "a merged copy that no stage proposes is not used: $root/$path" >&2; continue; }
  final="$apply/proposed/$root/$path"
  mkdir -p "$(dirname "$final")"
  merged=$(awk -F'\t' -v r="$root" -v p="$path" '$1 == r && $2 == p && $3 == "merged" { print $4; exit }' "$list")
  recorded=""
  [ -z "$merged" ] || recorded=$(base_record "$root" "$path" "$day"/merged/proposed/*base.tsv)
  [ -n "$recorded" ] || recorded=$(base_record "$root" "$path" "$day"/*/proposed/*base.tsv)
  copies=$(awk -F'\t' -v r="$root" -v p="$path" '$1 == r && $2 == p { print $4 }' "$list")
  if [ -n "$merged" ]; then
    cp -p "$merged" "$final"
  else
    base=/dev/null
    if [ "$(grep -c . <<<"$copies")" -gt 1 ]; then
      base=$(merge_base "$root/$path" "$target" "$recorded") || { echo "$root/$path" >> "$apply/stale-base.txt"; continue; }
    fi
    first=1
    while IFS= read -r copy; do
      if [ "$first" = 1 ]; then cp -p "$copy" "$final"; first=0; continue; fi
      if ! git merge-file -q "$final" "$base" "$copy"; then echo "$root/$path" >> "$apply/conflicts.txt"; fi
    done <<<"$copies"
  fi
  if [ -e "$target" ] && cmp -s "$final" "$target"; then rm -f "$final"; continue; fi
  if [ -n "$worktree" ] && [ -n "$merged" ] && [ "$layer" = plugin ] && [ -n "$recorded" ] && [ "$(sha "$target")" != "$recorded" ]; then echo "$root/$path" >> "$apply/stale-merged.txt"; continue; fi
  if [ -n "$merged" ]; then want_sha=$(sha "$target"); else want_sha=${recorded:-$(sha "$target")}; fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$layer" "$root" "$path" "$target" "$want_sha" "$final" "$stages" >> "$apply/targets.tsv"
  if [ -e "$target" ]; then diff -u "$target" "$final" >> "$apply/patches.diff"; else diff -u /dev/null "$final" >> "$apply/patches.diff"; fi
done
rm -f "$list"

stop=0
if [ -s "$apply/conflicts.txt" ]; then
  echo "two stages changed the same lines. Write the merged copy to $day/merged/proposed/<root>/<path> and run again:" >&2
  sort -u "$apply/conflicts.txt" >&2
  stop=1
fi
if [ -s "$apply/stale-base.txt" ]; then
  echo "the live file is not the base that base.tsv records, and $snapshots holds no copy of that base. Write the merged copy to $day/merged/proposed/<root>/<path>, or rebase the stage copies onto the live file and record its sha in base.tsv, then run again:" >&2
  sort -u "$apply/stale-base.txt" >&2
  stop=1
fi
if [ -s "$apply/stale-merged.txt" ]; then
  echo "the plugin file is not the base that base.tsv records for its merged copy. Make the merged copy again from that file, record its sha in $day/merged/proposed/base.tsv and run again:" >&2
  sort -u "$apply/stale-merged.txt" >&2
  stop=1
fi
[ "$stop" = 0 ] || exit 1

write_script() {
  cat > "$apply/$1" <<SCRIPT
#!/usr/bin/env bash
set -uo pipefail
targets='$apply/targets.tsv'
backups='$learning/backups/$date'
rollback='$apply/rollback'
checkout='$plugin_root'
day='$day'
layers='$2'
SCRIPT
  cat >> "$apply/$1" <<'SCRIPT'
sha() { if [ -e "$1" ]; then shasum -a 256 "$1" | cut -d' ' -f1; else echo absent; fi; }
skip=''
rows() { skip="$skip" awk -F'\t' -v layers="$layers" 'BEGIN { n = split(ENVIRON["skip"], s, "\n"); for (i = 1; i <= n; i++) skipped[s[i]] = 1 } NR > 1 && index(" " layers " ", " " $1 " ") && !($4 in skipped)' "$targets"; }
restore() {
  rows | while IFS=$'\t' read -r layer root path target want proposed stages; do
    if [ -e "$rollback/$root/$path" ]; then cp -p "$rollback/$root/$path" "$target"; elif [ "$want" = absent ]; then rm -f "$target"; fi
  done
}
abort() { echo "$1: every target restored"; restore; exit 4; }
[ -n "$(rows)" ] || { echo "no target for: $layers"; exit 0; }
case " $layers " in
  *" plugin "*)
    if [ -d "$checkout/.git" ]; then
      echo "$checkout is the live checkout, nothing applied. Make a worktree with sin-flow-worktree, run make-apply.sh $day <worktree>, then run this script again."
      exit 6
    fi
    ;;
esac
stale=0
while IFS=$'\t' read -r layer root path target want proposed stages; do
  [ "$(sha "$target")" = "$want" ] && continue
  if [ "$want" = absent ]; then
    echo "exists live with other text, this target not applied: $target"
    skip+="$target"$'\n'
    continue
  fi
  echo "changed since the proposal, nothing applied: $target"
  stale=1
done < <(rows)
[ "$stale" = 0 ] || exit 3
while IFS=$'\t' read -r layer root path target want proposed stages; do
  if [ "$want" != absent ]; then
    mkdir -p "$(dirname "$backups/$path")" "$(dirname "$rollback/$root/$path")" || abort "backup folder failed: $target"
    [ -e "$backups/$path" ] || cp -p "$target" "$backups/$path" || abort "backup failed: $target"
    cp -p "$target" "$rollback/$root/$path.part" && cmp -s "$target" "$rollback/$root/$path.part" && mv "$rollback/$root/$path.part" "$rollback/$root/$path" || { rm -f "$rollback/$root/$path.part"; abort "rollback copy failed: $target"; }
  fi
  mkdir -p "$(dirname "$target")"
  if cp -p "$proposed" "$target.new" && mv "$target.new" "$target" && cmp -s "$proposed" "$target"; then
    echo "applied $target"
  else
    echo "apply failed, every target restored: $target"
    restore
    exit 4
  fi
done < <(rows)
case " $layers " in
  *" plugin "*)
    if ! (cd "$checkout" && bash scripts/check-layers.sh); then
      echo "check-layers.sh failed, every target restored"
      restore
      exit 5
    fi
    ;;
esac
SCRIPT
  chmod +x "$apply/$1"
}
write_script apply-user.sh 'user profile'
write_script apply-plugin.sh plugin
write_script apply-author.sh author
cat "$apply/targets.tsv"
