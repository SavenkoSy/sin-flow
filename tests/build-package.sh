#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$root/bin:$PATH"
script="$root/skills/review/reference/build-package.sh"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export FLOW_HOME="$scratch/home" CLAUDE_CONFIG_DIR="$scratch/home"
unset $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

expect_has() {
  cases=$((cases + 1))
  case "$3" in *"$2"*) ;; *) fail "$1: want substring [$2], got [$3]" ;; esac
}

mkdir -p "$FLOW_HOME/profiles/widgets"
printf -- '---\nkey: widgets\nrepo.slug: acme/widgets\nmeasure.doc: none\n---\n' > "$FLOW_HOME/profiles/widgets/profile.md"

repo="$scratch/repo"
git init -q -b main "$repo"
git -C "$repo" remote add origin https://github.com/acme/widgets.git
printf 'a\n' > "$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" commit -qm base
git -C "$repo" switch -qc feature
printf 'b\n' >> "$repo/a.txt"
git -C "$repo" commit -qam change
printf '# plan\n' > "$scratch/plan.md"
printf 'final-review round 4\n' > "$scratch/progress.md"

run() {
  local rc=0
  out=$(cd "$repo" && bash "$script" "$@" 2>"$scratch/err") || rc=$?
  code=$rc
}

run exec main "$scratch/final-review-4" --intent "$scratch/plan.md" --notes "$scratch/progress.md" --depth quick --round 4
expect_eq "round 4 exits 3" 3 "$code"
expect_eq "round 4 names the cap" "round cap: round 4 refused, at most 3" "$out"
expect_eq "round 4 builds no package" no "$([ -e "$scratch/final-review-4" ] && echo yes || echo no)"

run exec main "$scratch/final-review-7" --intent "$scratch/plan.md" --round 7
expect_eq "round 7 exits 3" 3 "$code"

run exec main "$scratch/final-review-3" --intent "$scratch/plan.md" --notes "$scratch/progress.md" --depth quick --round 3
expect_eq "round 3 builds" 0 "$code"
expect_eq "round 3 prints the package" "$(cd "$scratch/final-review-3" && pwd -P)" "$out"
expect_has "round 3 has a manifest" "MODE=exec" "$(cat "$scratch/final-review-3/manifest.env")"

run exec main "$scratch/final-review-5" --intent "$scratch/plan.md"
expect_eq "no round flag is not capped" 0 "$code"

run exec main "$scratch/final-review" --intent "$scratch/plan.md" --round 1
expect_eq "round 1 builds" 0 "$code"

run exec main "$scratch/bad" --intent "$scratch/plan.md" --round x
expect_eq "a round that is not a number is a usage error" 1 "$code"

run pr 12 "$scratch/pr" --round 2
expect_eq "round in pr mode is a usage error" 1 "$code"

printf '*.enc diff=vault\n' > "$repo/.gitattributes"
printf 'cipher-one\n' > "$repo/app.enc"
git -C "$repo" add -A
git -C "$repo" commit -qm vault
git -C "$repo" config diff.vault.textconv 'echo CLEAR-SECRET; cat'
expect_has "the driver prints the marker in a plain diff" "CLEAR-SECRET" "$(git -C "$repo" diff main HEAD)"
run exec main "$scratch/vault" --intent "$scratch/plan.md"
expect_eq "a package with a textconv driver builds" 0 "$code"
expect_has "the patch holds the stored text" "+cipher-one" "$(cat "$scratch/vault/diff.patch")"
expect_eq "the patch holds no text of the driver" 0 "$(grep -c 'CLEAR-SECRET' "$scratch/vault/diff.patch" || true)"

echo "build-package: $cases cases ok"
