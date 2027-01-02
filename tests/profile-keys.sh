#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$root/bin:$PATH"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export FLOW_HOME="$scratch/home" CLAUDE_CONFIG_DIR="$scratch/home"
unset $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
mkdir -p "$FLOW_HOME/profiles"
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_eq() {
  cases=$((cases + 1))
  [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"
}

mk() {
  local key="$1"
  shift
  mkdir -p "$FLOW_HOME/profiles/$key"
  { printf -- '---\nkey: %s\nrepo.slug: acme/%s\nmeasure.doc: none\n' "$key" "$key"; printf '%s\n' "$@"; printf -- '---\n'; } > "$FLOW_HOME/profiles/$key/profile.md"
}

key_in() { (cd "$1" && sin-flow-profile key 2>&1) || true; }

mk p
mk q
mkdir -p "$FLOW_HOME/work/p/7/final-review" "$FLOW_HOME/work/gone/7" "$FLOW_HOME/work/_shared" "$scratch/plain" "$scratch/code/work/p/7"
git init -q "$FLOW_HOME"
git -C "$FLOW_HOME" remote add origin git@github.com:acme/notes.git
git init -q "$scratch/code"
git -C "$scratch/code" remote add origin git@github.com:acme/q.git
expect_eq "the work folder of a unit" p "$(key_in "$FLOW_HOME/work/p/7")"
expect_eq "a folder below it" p "$(key_in "$FLOW_HOME/work/p/7/final-review")"
expect_eq "the work folder of the key" p "$(key_in "$FLOW_HOME/work/p")"
expect_eq "a folder as an argument is asked for its repo" "no profile for acme/notes" "$(sin-flow-profile key "$FLOW_HOME/work/p/7" 2>&1 || true)"
ln -s "$FLOW_HOME" "$scratch/link"
expect_eq "a link to the flow home" p "$(key_in "$scratch/link/work/p/7")"
expect_eq "a flow home that is a link" p "$(FLOW_HOME="$scratch/link" key_in "$FLOW_HOME/work/p/7")"
expect_eq "a work folder with no profile" "no profile for acme/notes" "$(key_in "$FLOW_HOME/work/gone/7")"
expect_eq "a folder of work that is no key" "no profile for acme/notes" "$(key_in "$FLOW_HOME/work/_shared")"
expect_eq "the folder of all work" "no profile for acme/notes" "$(key_in "$FLOW_HOME/work")"
expect_eq "the flow home" "no profile for acme/notes" "$(key_in "$FLOW_HOME")"
expect_eq "a folder work/<key> in a checkout" q "$(key_in "$scratch/code/work/p/7")"
expect_eq "a folder outside git" "no profile for $(cd "$scratch/plain" && pwd)" "$(key_in "$scratch/plain")"
mk p 'review.ignored_approvers: bot-a'
expect_eq "a field of the key in the work folder" bot-a "$(cd "$FLOW_HOME/work/p/7" && sin-flow-profile "$(sin-flow-profile key)" get review.ignored_approvers)"

check() {
  local want=$1 line=$2
  mk p "$line"
  expect_eq "validate $line" "$want" "$(sin-flow-profile validate p 2>&1 || true)"
}
for v in 'pr-checks' 'brakeman, i18n-tasks' '"brakeman i18n-tasks"' 'bin/lint.sh' 'lint:css'; do check "OK p" "gates.light: $v"; done
check "FAIL p: gates.light 'bin/lint && rm' is not a list of command names" 'gates.light: bin/lint && rm'
check "FAIL p: gates.light '\`brakeman\`' is not a list of command names" 'gates.light: `brakeman`'
check "OK p (review.preship_agent is not read any more: name the reviewer in the option extra_reviewers)" 'review.preship_agent: team-reviewer'
for v in octocat a octo-cat-9; do check "OK p" "merge.by: $v"; done
for v in @octocat 'octo cat' octocat- -octocat octo--cat octo_cat "$(printf 'a%.0s' $(seq 1 40))"; do check "FAIL p: merge.by '$v' is not a GitHub login" "merge.by: $v"; done
for v in Europe/Kyiv UTC America/Argentina/Buenos_Aires; do check "OK p" "merge.zone: $v"; done
for v in Kyiv Europe/Nowhere ../etc Europe /etc/passwd; do check "FAIL p: merge.zone '$v' is not a name of a time zone" "merge.zone: $v"; done

echo "ok: $cases cases"
