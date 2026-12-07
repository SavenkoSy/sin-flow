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
export FLOW_LEARNING_DIR="$scratch/learning"
mkdir -p "$HOME" "$FLOW_HOME/profiles/acme" "$FLOW_HOME/profiles/acme-shop" "$scratch/reviews" "$scratch/run"
printf 'key: acme\nrepo.slug: o/acme\n' > "$FLOW_HOME/profiles/acme/profile.md"
printf 'key: acme-shop\nrepo.slug: o/shop\n\n## Never\n\n- Never read a table with no tenant filter.\n- Never call the mailer\n  inside a transaction.\n\n## Other\n\n- not a rule\n' > "$FLOW_HOME/profiles/acme-shop/profile.md"

review() {
  local dir="$scratch/reviews/$1.findings"
  mkdir -p "$dir"
  printf 'LENS: code · 3 findings\nF1 | app/a.rb:%s | [%s] the second run starts from a stale cursor\nF2 | app/b.rb:4 | [contract] the field changed its type\nF3 | app/c.rb:9 | a claim with no tag\n' "$2" "${3:-paths}" > "$dir/code.md"
  cat > "$dir/verdict.md"
}
stale() {
  review "$1" "$2" "${3:-paths}" <<ROWS
VERIFY · 1 in · 1 kept · 0 rejected · blocking no
K1 | ${4:-med} | reproduces | app/a.rb:$2 | the cursor is stale
  from: code/F1
BLOCKING: no · no high
ROWS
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
stale acme-shop-8-89abcdef 20 paths,contract
stale acme-shop-8-00000000 20 contract,paths
stale acme-shop-fix-login 30 paths high
stale acme-shop-ss-task-gh-12-cursor-final-review 40
stale acme-shop-ss-task-gh-12-cursor-final-review-2 41
stale acme-shop-9-1234abcd 42
printf '# o/shop · PR 9 · [GH-12] The cursor after a retry\n\ntext GH-99\n' > "$scratch/reviews/acme-shop-9-1234abcd.md"

run="$scratch/run"
out=$("$S/findings.sh" "$run")
[ -z "$out" ] || fail "case 1: the default 0 prints no row: got $out"
[ ! -e "$run/patterns" ] && [ ! -e "$FLOW_LEARNING_DIR" ] || fail "case 1: 0 writes no work list and no memory"
f="$run/findings.tsv"
[ "$(head -1 "$f")" = $'repo\treview\tsha8\tk\tseverity\tkind\tfile\tline\tclaim' ] || fail "case 2: the findings header"
[ "$(sed -n 2p "$f")" = $'acme-shop\t7\t0123abcd\tK1\tmed\tpaths\tapp/a.rb\t10\tthe cursor is stale | after a retry' ] || fail "case 2: the first row: $(sed -n 2p "$f")"
grep -q possible "$f" && fail "case 3: a possible row is in findings.tsv"
grep -q 'the field changed' "$f" && fail "case 3: the claim of a possible row is in findings.tsv"
[ "$(awk -F'\t' '$4 == "K3" { print $6 }' "$f")" = - ] || fail "case 4: a row with no tag has the kind -"
[ "$(awk -F'\t' '$2 == "fix-login" { print $1 "/" $3 "/" $5 }' "$f")" = acme-shop/-/high ] || fail "case 5: a branch review has no sha8"
[ "$(wc -l < "$f" | tr -d ' ')" = 9 ] || fail "case 6: eight rows and a header, got $(wc -l < "$f")"
[ -z "$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=0 "$S/findings.sh" patterns)" ] || fail "case 7: 0 prints no pattern"

export CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=4
out=$("$S/findings.sh" "$run")
[ "$out" = $'acme-shop\t8' ] || fail "case 8: one row for each repo with its count of new findings: got $out"
new="$run/patterns/acme-shop.new.tsv"
[ "$(head -1 "$new")" = $'review_file\tk\tticket\tkind\tfile_line\tclaim' ] || fail "case 9: the work list header"
[ "$(sed -n 2p "$new")" = $'acme-shop-7-0123abcd\tK1\tpr-7\tpaths\tapp/a.rb:10\tthe cursor is stale | after a retry' ] || fail "case 9: the first work row: $(sed -n 2p "$new")"
ticket() { awk -F'\t' -v r="$1" '$1 == r { print $3 }' "$new" | sort -u; }
[ "$(ticket acme-shop-8-89abcdef)/$(ticket acme-shop-8-00000000)" = pr-8/pr-8 ] || fail "case 10: a PR number is the ticket of each of its reviews"
[ "$(ticket acme-shop-ss-task-gh-12-cursor-final-review)/$(ticket acme-shop-ss-task-gh-12-cursor-final-review-2)" = gh-12/gh-12 ] || fail "case 11: the final-review suffixes give one ticket"
[ "$(ticket acme-shop-9-1234abcd)" = gh-12 ] || fail "case 12: the ticket comes from the first line of the review file: $(ticket acme-shop-9-1234abcd)"
[ "$(ticket acme-shop-fix-login)" = fix-login ] || fail "case 13: a branch review with no issue keeps its name"
[ "$(cat "$run/patterns/acme-shop.slugs.tsv")" = $'slug\tcheck_kind\tdescription' ] || fail "case 14: an empty memory gives an empty slug list"

reply="$scratch/reply.txt"
cat > "$reply" <<'ROWS'
I found one pattern.
SLUG | stale-cursor | script | The second run starts from a stale cursor | after a retry.
SLUG | bad slug | lint | A slug with a space.
ROW | acme-shop-7-0123abcd | K1 | stale-cursor
ROW | acme-shop-7-0123abcd | K3 | -
ROW | acme-shop-8-89abcdef | K1 | stale-cursor
ROW | acme-shop-8-00000000 | K1 | stale-cursor
ROW | acme-shop-fix-login | K1 | stale-cursor
ROW | acme-shop-ss-task-gh-12-cursor-final-review | K1 | stale-cursor
ROW | acme-shop-ss-task-gh-12-cursor-final-review-2 | K1 | stale-cursor
ROW | acme-shop-9-1234abcd | K1 | no-such-slug
ROW | acme-shop-1-00000000 | K1 | stale-cursor
ROWS
"$S/findings.sh" ingest "$run" acme-shop "$reply" 2> "$scratch/err" && fail "case 15: a reply with a bad row exits 0"
grep -q '^not a slug row: SLUG | bad slug' "$scratch/err" && grep -q '^no such slug: ROW | acme-shop-9-1234abcd' "$scratch/err" && grep -q '^1 findings of acme-shop have no row in the reply$' "$scratch/err" || fail "case 15: the messages: $(cat "$scratch/err")"
rows="$FLOW_LEARNING_DIR/pattern-rows.tsv"
slugs="$FLOW_LEARNING_DIR/patterns.tsv"
[ "$(sed -n 2p "$rows")" = $'acme-shop\tstale-cursor\tpr-7\tacme-shop-7-0123abcd\tK1\tpaths\tapp/a.rb:10\tthe cursor is stale | after a retry' ] || fail "case 16: the first memory row: $(sed -n 2p "$rows")"
[ "$(wc -l < "$rows" | tr -d ' ')" = 8 ] || fail "case 16: seven rows and a header, got $(wc -l < "$rows")"
[ "$(sed -n 2p "$slugs")" = $'acme-shop\tstale-cursor\tThe second run starts from a stale cursor | after a retry.\tscript\t'"$(date +%F)"$'\t-' ] || fail "case 17: the slug row: $(sed -n 2p "$slugs")"
[ "$(wc -l < "$slugs" | tr -d ' ')" = 2 ] || fail "case 17: a bad slug row is not saved"

out=$("$S/findings.sh" "$run")
[ "$out" = $'acme-shop\t1' ] || fail "case 18: a finding in the memory is not listed again: got $out"
[ "$(sed -n 2p "$run/patterns/acme-shop.slugs.tsv")" = $'stale-cursor\tscript\tThe second run starts from a stale cursor | after a retry.' ] || fail "case 18: the slug list for the reader"
out=$("$S/findings.sh" patterns | cut -f1-4)
[ "$out" = $'acme-shop\tstale-cursor\t4\t6' ] || fail "case 19: six rows on four tickets: got $out"
printf 'ROW | acme-shop-9-1234abcd | K1 | stale-cursor\n' > "$reply"
"$S/findings.sh" ingest "$run" acme-shop "$reply" || fail "case 20: a full reply exits $?"
[ -z "$("$S/findings.sh" "$run")" ] || fail "case 20: no new finding prints no row"
want=$'acme-shop\tstale-cursor\t4\t7\tscript\tThe second run starts from a stale cursor | after a retry.'
out=$("$S/findings.sh" patterns)
[ "$out" = "$want" ] || fail "case 21: a second review of one ticket adds a row and no ticket, and two tag orders are one pattern: got $out"
[ -z "$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=5 "$S/findings.sh" patterns)" ] || fail "case 22: a pattern below the limit is not printed"
printf 'never_line\trule_id\tpr\tdate\n-\tscript:stale-cursor\thttps://example.com/o/shop/pull/9\t2026-01-02\n' > "$FLOW_HOME/profiles/acme-shop/checks.tsv"
[ -z "$("$S/findings.sh" patterns)" ] || fail "case 23: a pattern with a checks.tsv row is not printed"
rm "$FLOW_HOME/profiles/acme-shop/checks.tsv"
"$S/findings.sh" proposed acme-shop stale-cursor
[ "$(awk -F'\t' 'NR == 2 { print $6 }' "$slugs")" = "$(date +%F)" ] || fail "case 24: proposed sets the date"
[ -z "$("$S/findings.sh" patterns)" ] || fail "case 24: a proposed pattern is not printed"

export FLOW_LEARNING_DIR="$scratch/seeded"
printf 'repo\tslug\tticket\treview_file\tk\tkind\tfile_line\tclaim\nacme-shop\tstale-cursor\tpr-7\tacme-shop-7-0123abcd\tK1\tpaths\tapp/a.rb:10\tthe cursor is stale\nacme-shop\tone-off\tpr-7\tacme-shop-7-0123abcd\tK3\t-\tapp/c.rb:9\ta claim with no tag\nacme\tlong-line\tgh-3\tacme-3-00000000\tK1\tstyle\tapp/d.rb:1\tthe line is long\n' > "$scratch/split-rows.tsv"
printf 'repo\tslug\tprs_script\ttickets\trows\tcheck_kind\trule_sketch\tdescription\tmerged_from\nacme-shop\tstale-cursor\t1\t1\t1\tgrep check\tA sketch.\tThe second run starts from a stale cursor.\t\nacme-shop\tone-off\t1\t1\t1\t\t\t\t\nacme\tlong-line\t1\t1\t1\trubocop cop\t-\tA line is too long.\t\nacme\tno-lock\t1\t1\t1\tjudgement only\t-\tA write with no lock.\t\nacme\tloose-type\t1\t1\t1\ttype/API change\t-\tA field with a loose type.\t\n' > "$scratch/split-patterns.tsv"
"$S/findings.sh" import "$scratch/split-rows.tsv" "$scratch/split-patterns.tsv"
"$S/findings.sh" import "$scratch/split-rows.tsv" "$scratch/split-patterns.tsv"
rows="$FLOW_LEARNING_DIR/pattern-rows.tsv"
slugs="$FLOW_LEARNING_DIR/patterns.tsv"
[ "$(wc -l < "$rows" | tr -d ' ')/$(wc -l < "$slugs" | tr -d ' ')" = 4/5 ] || fail "case 25: a second import adds no row: $(wc -l < "$rows")/$(wc -l < "$slugs")"
[ "$(awk -F'\t' '$5 == "K3" { print $2 }' "$rows")" = - ] || fail "case 26: a one-off row has no pattern"
grep -q one-off "$slugs" && fail "case 26: one-off is not a slug"
[ "$(awk -F'\t' 'NR > 1 { printf "%s=%s ", $2, $4 }' "$slugs")" = "stale-cursor=script long-line=lint no-lock=judgement loose-type=structure " ] || fail "case 27: the check kinds: $(awk -F'\t' 'NR > 1 { printf "%s=%s ", $2, $4 }' "$slugs")"
[ "$(sed -n 2p "$slugs")" = $'acme-shop\tstale-cursor\tThe second run starts from a stale cursor.\tscript\t'"$(date +%F)"$'\t-' ] || fail "case 27: the first slug row: $(sed -n 2p "$slugs")"
out=$("$S/findings.sh" "$run")
[ "$out" = $'acme-shop\t6' ] || fail "case 28: an imported finding is not listed again: got $out"
grep -q $'^acme-shop-7-0123abcd\t' "$run/patterns/acme-shop.new.tsv" && fail "case 28: the work list holds an imported finding"
[ "$(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=1 "$S/findings.sh" patterns | cut -f1-5)" = $'acme-shop\tstale-cursor\t1\t1\tscript\nacme\tlong-line\t1\t1\tlint' ] || fail "case 29: the imported patterns: $(CLAUDE_PLUGIN_OPTION_CHECK_REPEAT=1 "$S/findings.sh" patterns | cut -f1-5)"
unset CLAUDE_PLUGIN_OPTION_CHECK_REPEAT

line='Never call the mailer inside a transaction.'
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: none' ] || fail "case 30: no checks.tsv: got $out"
printf 'never_line\trule_id\tpr\tdate\n%s\tno-mailer-in-transaction\thttps://example.com/o/shop/pull/9\t2026-01-02\n' "$line" > "$FLOW_HOME/profiles/acme-shop/checks.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: no-mailer-in-transaction' ] || fail "case 31: a line with a checks.tsv row: got $out"
out=$("$S/never.sh" acme) || fail "case 32: a profile with no Never section exits $?"
[ -z "$out" ] || fail "case 32: a profile with no Never section prints no line: got $out"

printf 'id\ttool\tpattern\tmessage\tnever\nno-mailer\tBash\tmailer\tStop.\tNever call the mailer\nno-other\tBash\tother\tStop.\t-\n' > "$FLOW_HOME/profiles/acme-shop/guards.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: none\n'"$line"$'\tenforced: no-mailer-in-transaction,guard:no-mailer' ] || fail "case 33: a line with a checks.tsv row and a guard: got $out"
rm "$FLOW_HOME/profiles/acme-shop/checks.tsv"
printf 'no-table\tBash\ttable\tStop.\tNever read a table\nno-filter\tEdit\t^db/\tStop.\tNever read\n' >> "$FLOW_HOME/profiles/acme-shop/guards.tsv"
out=$("$S/never.sh" acme-shop)
[ "$out" = "Never read a table with no tenant filter."$'\tenforced: guard:no-table,no-filter\n'"$line"$'\tenforced: guard:no-mailer' ] || fail "case 34: two guards on one line: got $out"

echo "ok: 34 cases"
