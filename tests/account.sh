#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export PATH="$root/bin:$PATH"
unset FLOW_FRONT FLOW_UNIT FLOW_CONFIG_DIR CLAUDE_CONFIG_DIR $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export HOME="$scratch/home" FLOW_HOME="$scratch/home/.claude/sin-flow"
state="$HOME/.claude/state/sessions"
now=$(date +%s)
hour=3600
day=86400
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
want() { [ "$2" = "$3" ] || fail "$1: want [$2], got [$3]"; cases=$((cases + 1)); }
has() { case "$3" in *"$2"*) cases=$((cases + 1)) ;; *) fail "$1: want [$2] in [$3]" ;; esac; }

login() { jq -cn --arg id "$2" '{oauthAccount: {accountUuid: $id}}' > "$1"; }
fresh() {
  rm -rf "$HOME"
  mkdir -p "$state" "$FLOW_HOME" "$HOME/.claude-b" "$HOME/.claude-c"
  login "$HOME/.claude.json" a
  login "$HOME/.claude-b/.claude.json" b
  login "$HOME/.claude-c/.claude.json" c
}
n=0
reading() {
  local file
  n=$((n + 1))
  file="$state/s$n.json"
  jq -cn --arg h "$1" --argjson u5 "$2" --argjson r5 "$3" --argjson u7 "$4" --argjson r7 "$5" \
    '{limit_5h: $u5, limit_5h_reset: $r5, limit_7d: $u7, limit_7d_reset: $r7, config_home: $h}' > "$file"
  touch -t "$(date -r $((now - ${6:-30} * 60)) +%Y%m%d%H%M 2>/dev/null || date -d "@$((now - ${6:-30} * 60))" +%Y%m%d%H%M)" "$file"
}
picked() { sin-flow-account pick "$@" | cut -f1 | sed "s#^$HOME/##"; }
why() { sin-flow-account pick "$@" | cut -f2; }
in_h() { echo $((now + $1 * hour)); }
in_d() { echo $((now + $1 * day)); }
a="$HOME/.claude" b="$HOME/.claude-b" c="$HOME/.claude-c"

fresh
reading "$a" 40 "$(in_h 2)" 50 "$(in_d 3)"
reading "$b" 5 "$(in_h 2)" 10 "$(in_d 1)"
want "default rule keeps the caller" .claude "$(picked --stage exec)"
reading "$a" 95 "$(in_h 2)" 50 "$(in_d 3)"
want "default rule leaves a full caller" .claude-b "$(picked --stage exec)"
reading "$a" 10 "$(in_h 3)" 99 "$(in_d 3)"
reading "$b" 5 "$(in_h 2)" 10 "$(in_d 1)"
want "default rule leaves a caller with a full week" .claude-b "$(picked --stage exec)"
want "a named account wins" "/x/y	named by the caller" "$(FLOW_CONFIG_DIR=/x/y sin-flow-account pick)"

export CLAUDE_PLUGIN_OPTION_ACCOUNT_PICK=spend
fresh
reading "$a" 10 "$(in_h 3)" 70 "$(in_d 5)"
reading "$b" 10 "$(in_h 3)" 50 "$(in_d 1)"
reading "$c" 10 "$(in_h 3)" 40 "$(in_d 6)"
want "the week that resets first with room is spent first" .claude-b "$(picked --stage exec)"
has "the reason names the room" "b: 50 % of the week goes in" "$(why --stage exec)"
want "one line and exit 0" 1 "$(sin-flow-account pick --stage exec | wc -l | tr -d ' ')"

fresh
reading "$a" 20 "$(in_h 1)" 40 "$(in_d 3)"
reading "$b" 20 "$(in_h 4)" 40 "$(in_d 3)"
want "equal weeks: the 5-hour window that resets first" .claude "$(picked --stage exec)"

fresh
reading "$a" 97 "$(in_h 3)" 30 "$(in_d 1)"
reading "$b" 20 "$(in_h 3)" 60 "$(in_d 6)"
want "a full 5-hour window with a far reset is passed over" .claude-b "$(picked --stage exec)"
fresh
reading "$a" 97 $((now + 600)) 30 "$(in_d 1)"
reading "$b" 20 "$(in_h 3)" 60 "$(in_d 6)"
want "a nearly full window that resets in minutes is no obstacle" .claude "$(picked --stage exec)"
fresh
reading "$a" 95 "$(in_h 3)" 30 "$(in_d 1)"
reading "$b" 20 "$(in_h 3)" 60 "$(in_d 6)"
want "an ingest fits where an exec does not: exec" .claude-b "$(picked --stage exec)"
want "an ingest fits where an exec does not: ingest" .claude "$(picked --stage sin-flow:ingest)"

fresh
reading "$a" 99 $((now - 60)) 30 "$(in_d 1)" 300
reading "$b" 20 "$(in_h 3)" 60 "$(in_d 6)"
want "a window past its reset is empty" .claude "$(picked --stage exec)"
has "list shows the closed window" "main	$a	0	-	30" "$(sin-flow-account list | head -1)"
fresh
reading "$a" 10 "$(in_h 3)" 99 $((now - 3 * day)) 5000
reading "$b" 20 "$(in_h 3)" 60 "$(in_d 6)"
want "a week past its reset is empty" "0" "$(sin-flow-account list | head -1 | cut -f5)"

fresh
reading "$a" 90 "$(in_h 3)" 50 "$(in_d 3)" 40
reading "$a" 30 "$(in_h 3)" 45 "$(in_d 3)" 1
want "an idle tab that writes old numbers later does not win" "90 50" "$(sin-flow-account list | head -1 | cut -f3,5 | tr '\t' ' ')"
reading "$a" 2 "$(in_h 5)" 1 "$(in_d 3)" 1
want "a manual reset wins over the higher old numbers" "2 1" "$(sin-flow-account list | head -1 | cut -f3,5 | tr '\t' ' ')"

fresh
reading "$a" 60 "$(in_h 4)" 40 "$(in_d 2)"
reading "$b" 60 "$(in_h 4)" 42 "$(in_d 2)"
want "before the hand-out" .claude "$(picked --stage exec)"
for h in 1 2 3; do printf '%s\tterm_%s\t/x\texec\tu%s\t-\t%s\tn\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$h" "$h" "$a"; done > "$FLOW_HOME/tabs.tsv"
want "work of the last minutes counts before the percent moves" .claude-b "$(picked --stage exec)"
sed "s/^[^	]*/$((now - 2 * hour))/" "$FLOW_HOME/tabs.tsv" > "$FLOW_HOME/t" && mv "$FLOW_HOME/t" "$FLOW_HOME/tabs.tsv"
want "old rows of the tab log do not count" .claude "$(picked --stage exec)"
for h in 1 2 3; do printf '%s\tterm_%s\t/x\tshell\tu%s\t-\t%s\tn\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$h" "$h" "$a"; done > "$FLOW_HOME/tabs.tsv"
want "a plain shell is no work" .claude "$(picked --stage exec)"
printf 'ts\tkey\tid\tstage\tsession\turl\taccount\tstate\n%s\tk\ti\texec\ts\tu\t%s\topen\n%s\tk\ti\texec\ts\tu\t%s\tclosed\n' \
  "$(date -u +%Y%m%dT%H%M%SZ)" "$a" "$(date -u +%Y%m%dT%H%M%SZ)" "$b" > "$FLOW_HOME/cloud-sessions.tsv"
want "an open cloud session counts as a tab, a closed one does not" "1 0" "$(sin-flow-account list | cut -f7 | head -2 | tr '\n' ' ' | sed 's/ $//')"

fresh
reading "$a" 10 "$(in_h 3)" 90 "$(in_d 6)"
reading "$b" 10 "$(in_h 3)" 10 "$(in_d 1)"
printf '{}' > "$HOME/.claude-b/.claude.json"
want "an account that is not signed in is not offered" .claude "$(picked --stage exec)"
want "and list has no row for it" 0 "$(sin-flow-account list | grep -c '^b	' || true)"
want "an account with no reading comes last" "no reading yet" "$(sin-flow-account list | grep '^c	' | cut -f9)"

fresh
login "$HOME/.claude-c/.claude.json" b
reading "$b" 80 "$(in_h 3)" 50 "$(in_d 3)"
reading "$c" 10 "$(in_h 3)" 20 "$(in_d 3)"
want "two folders of one login are one account" 2 "$(sin-flow-account list | wc -l | tr -d ' ')"
want "and share the higher number" 80 "$(sin-flow-account list | grep '^b	' | cut -f3)"
mkdir -p "$scratch/terminal/home"
login "$scratch/terminal/home/.claude.json" b
reading "$scratch/terminal/home" 85 "$(in_h 3)" 50 "$(in_d 3)"
want "a folder of the terminal app counts for its login" 85 "$(sin-flow-account list | grep '^b	' | cut -f3)"

fresh
rm -r "$HOME/.claude-c"
reading "$a" 98 $((now + 90 * 60 + 30)) 50 "$(in_d 3)"
reading "$b" 98 "$(in_h 4)" 50 "$(in_d 3)"
want "all full: the account that is free first" .claude "$(picked --stage exec)"
has "all full: the reason says when" "each account is full, main has room first, at $(date -r $((now + 90 * 60 + 30)) +%H:%M 2>/dev/null || date -d "@$((now + 90 * 60 + 30))" +%H:%M)" "$(why --stage exec)"
waits=$(sin-flow-account wait --stage exec | cut -f1)
[ "$waits" -ge 89 ] && [ "$waits" -le 91 ] || fail "wait: want about 90 minutes, got [$waits]"
cases=$((cases + 1))
reading "$b" 5 "$(in_h 5)" 50 "$(in_d 3)"
want "wait is 0 when an account has room" 0 "$(sin-flow-account wait --stage exec | cut -f1)"

fresh
reading "$a" 10 "$(in_h 3)" 10 "$(in_d 1)"
reading "$b" 10 "$(in_h 3)" 60 "$(in_d 6)"
mkdir -p "$FLOW_HOME/profiles/shop"
printf -- '---\nkey: shop\naccounts: b, c\n---\n' > "$FLOW_HOME/profiles/shop/profile.md"
want "no key: every account" .claude "$(picked --stage exec)"
want "the profile limits the accounts" .claude-b "$(picked --stage exec --key shop)"
has "and the reason says so" "the profile allows b, c" "$(why --stage exec --key shop)"
want "the profile also limits the default rule" .claude-b "$(CLAUDE_PLUGIN_OPTION_ACCOUNT_PICK=limit picked --stage exec --key shop)"
printf -- '---\nkey: shop\naccounts: gone\n---\n' > "$FLOW_HOME/profiles/shop/profile.md"
has "a name that does not exist falls back to the caller" "none of gone is signed in" "$(why --key shop)"

fresh
want "no numbers at all: the caller" .claude "$(picked --stage exec)"
want "no numbers at all: the caller of another account" .claude-b "$(CLAUDE_CONFIG_DIR=$b picked --stage exec)"
jq -c --argjson at $(((now - 60) * 1000)) --arg r5 "$(jq -nr --argjson t "$(in_h 2)" '$t | todate | sub("Z$"; ".5+00:00")')" --arg r7 "$(jq -nr --argjson t "$(in_d 2)" '$t | todate | sub("Z$"; "+00:00")')" \
  '. + {cachedUsageUtilization: {accountUuid: "b", fetchedAtMs: $at, utilization: {five_hour: {utilization: 33, resets_at: $r5}, seven_day: {utilization: 44, resets_at: $r7}}}}' \
  "$b/.claude.json" > "$b/x" && mv "$b/x" "$b/.claude.json"
want "the usage that Claude Code keeps in the login file is a reading too" "33 44" "$(sin-flow-account list | grep '^b	' | cut -f3,5 | tr '\t' ' ')"
printf 'not json\n' > "$state/broken.json"
reading "$a" 10 "$(in_h 3)" 10 "$(in_d 1)"
want "a broken state file is skipped" .claude "$(picked --stage exec)"
rm -rf "$HOME/.claude/state"
want "no state folder: exit 0 and an account" 0 "$(sin-flow-account pick >/dev/null; echo $?)"

echo "account: $cases cases ok"
