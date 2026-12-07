#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$root/skills/learning/scripts"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export HOME="$scratch/home"
export CLAUDE_CONFIG_DIR="$HOME/.claude"
export FLOW_HOME="$scratch/flow"
export CLAUDE_PLUGIN_OPTION_REVIEWS_DIR="$scratch/reviews"
mkdir -p "$HOME" "$FLOW_HOME/profiles/acme" "$FLOW_HOME/profiles/acme-shop" "$scratch/reviews" "$scratch/run"
printf 'key: acme\nrepo.slug: o/acme\n' > "$FLOW_HOME/profiles/acme/profile.md"
printf 'key: acme-shop\nrepo.slug: o/shop\n\n## Never\n\n- Never read a table with no tenant filter.\n- Never call the mailer\n  inside a transaction.\n\n## Other\n\n- not a rule\n' > "$FLOW_HOME/profiles/acme-shop/profile.md"

review() {
  local dir="$scratch/reviews/$1.findings"
  mkdir -p "$dir"
  printf 'LENS: code · 3 findings\nF1 | app/a.rb:%s | [paths] the second run starts from a stale cursor\nF2 | app/b.rb:4 | [contract] the field changed its type\nF3 | app/c.rb:9 | a claim with no tag\n' "$2" > "$dir/code.md"
  cat > "$dir/verdict.md"
}

review acme-shop-7-0123abcd 10 <<'ROWS'
VERIFY · 3 in · 3 kept · 0 rejected · blocking no
K1 | med | reproduces | app/a.rb:10 | the cursor is stale | after a retry
  from: code/F1, code/F2
  explain: text
K2 | low | possible | app/b.rb:4 | the field changed its type
  from: code/F2
K3 | low | reproduces | app/c.rb:9 | a claim with no tag
  from: code/F3
R1 | code/F9 | rejected
BLOCKING: no · no high
ROWS
review acme-shop-8-89abcdef 20 <<'ROWS'
VERIFY · 1 in · 1 kept · 0 rejected · blocking no
K1 | med | reproduces | app/a.rb:20 | the cursor is stale
  from: code/F1
BLOCKING: no · no high
ROWS
review acme-shop-8-00000000 20 <<'ROWS'
VERIFY · 1 in · 1 kept · 0 rejected · blocking no
K1 | med | reproduces | app/a.rb:20 | the cursor is stale
  from: code/F1
BLOCKING: no · no high
ROWS
review acme-shop-fix-login 30 <<'ROWS'
VERIFY · 1 in · 1 kept · 0 rejected · blocking no
K1 | high | reproduces | app/a.rb:30 | the cursor is stale
  from: code/F1
BLOCKING: yes · K1
ROWS

out=$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=3 "$S/findings.sh" "$scratch/run")
[ "$out" = $'acme-shop\tpaths\t3\t4' ] || fail "case 1: a kind on three PRs is printed, and two reviews of one PR count once: got $out"
f="$scratch/run/findings.tsv"
[ "$(head -1 "$f")" = $'repo\treview\tsha8\tk\tseverity\tkind\tfile\tline\tclaim' ] || fail "case 2: the findings header"
[ "$(sed -n 2p "$f")" = $'acme-shop\t7\t0123abcd\tK1\tmed\tpaths\tapp/a.rb\t10\tthe cursor is stale | after a retry' ] || fail "case 2: the first row: $(sed -n 2p "$f")"
grep -q possible "$f" && fail "case 3: a possible row is in findings.tsv"
grep -q 'the field changed' "$f" && fail "case 3: the claim of a possible row is in findings.tsv"
[ "$(awk -F'\t' '$4 == "K3" { print $6 }' "$f")" = - ] || fail "case 4: a row with no tag has the kind -"
[ "$(awk -F'\t' '$2 == "fix-login" { print $1 "/" $3 "/" $5 }' "$f")" = acme-shop/-/high ] || fail "case 5: a branch review has no sha8"
[ "$(wc -l < "$f" | tr -d ' ')" = 6 ] || fail "case 6: five rows and a header, got $(wc -l < "$f")"
grep -q $'^acme-shop\t-\t1\t1$' "$scratch/run/kinds.tsv" || fail "case 7: kinds.tsv holds the kind -"

out=$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=4 "$S/findings.sh" "$scratch/run")
[ -z "$out" ] || fail "case 8: a kind below the limit is not printed: got $out"
out=$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=0 "$S/findings.sh" "$scratch/run")
[ -z "$out" ] || fail "case 9: 0 prints no row: got $out"
out=$("$S/findings.sh" "$scratch/run")
[ -z "$out" ] || fail "case 9: the default prints no row: got $out"
[ "$(wc -l < "$f" | tr -d ' ')" = 6 ] && [ "$(wc -l < "$scratch/run/kinds.tsv" | tr -d ' ')" = 3 ] || fail "case 10: 0 still writes both files"

line='Never call the mailer inside a transaction.'
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: none' ] || fail "case 11: no checks.tsv: got $out"
printf 'never_line\trule_id\tpr\tdate\n%s\tno-mailer-in-transaction\thttps://example.com/o/shop/pull/9\t2026-01-02\n' "$line" > "$FLOW_HOME/profiles/acme-shop/checks.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: no-mailer-in-transaction' ] || fail "case 12: a line with a checks.tsv row: got $out"
out=$("$S/never.sh" acme) || fail "case 13: a profile with no Never section exits $?"
[ -z "$out" ] || fail "case 13: a profile with no Never section prints no line: got $out"

printf 'id\ttool\tpattern\tmessage\tnever\nno-mailer\tBash\tmailer\tStop.\tNever call the mailer\nno-other\tBash\tother\tStop.\t-\n' > "$FLOW_HOME/profiles/acme-shop/guards.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: no-mailer-in-transaction,guard:no-mailer' ] || fail "case 14: a line with a checks.tsv row and a guard: got $out"
rm "$FLOW_HOME/profiles/acme-shop/checks.tsv"
printf 'no-table\tBash\ttable\tStop.\tNever read a table\nno-filter\tEdit\t^db/\tStop.\tNever read\n' >> "$FLOW_HOME/profiles/acme-shop/guards.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: guard:no-table,no-filter\n'"$line"$'\tenforced: guard:no-mailer' ] || fail "case 15: two guards on one line: got $out"

echo "ok: 15 cases"
