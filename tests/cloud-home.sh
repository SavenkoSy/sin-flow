#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
cases=0

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { cases=$((cases + 1)); }
has() { case "$2" in *"$3"*) ok ;; *) fail "$1: want [$3] in [$2]" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: [$3] must not be in [$2]" ;; *) ok ;; esac; }
is_file() { [ -f "$2" ] && ok || fail "$1: no file $2"; }
no_file() { [ ! -e "$2" ] && ok || fail "$1: $2 exists"; }

unset FLOW_FRONT FLOW_UNIT FLOW_FRONT_STAGE FLOW_FRONT_OPEN FLOW_CONFIG_DIR CLAUDE_CODE_REMOTE CLAUDE_ENV_FILE XDG_CONFIG_HOME $(compgen -e | grep '^CLAUDE_PLUGIN_OPTION_' || true)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HOME="$scratch/mac"
export CLAUDE_CONFIG_DIR="$HOME/.claude" FLOW_HOME="$HOME/.claude/sin-flow"
conf="$HOME/.claude"
mkdir -p "$conf/rules" "$conf/hooks" "$conf/dep/.venv/bin" "$FLOW_HOME/profiles/demo" "$FLOW_HOME/work/demo/12-3" "$FLOW_HOME/cloud" "$HOME/secrets"
export PATH="$root/bin:$PATH"

echo "# Rule A: tag each claim" > "$conf/rules/a.md"
echo "Write to someone@example.com for the keys" > "$conf/rules/mail.md"
echo "# Local machine only" > "$conf/rules/skip.md"
printf 'rules/skip.md\tabout the local machine\n' > "$FLOW_HOME/cloud/exclude.txt"
printf '#!/bin/sh\nexec "$HOME/.claude/dep/.venv/bin/python" "$HOME/.claude/dep/tool.py" "$(dirname "$0")/near.py"\nimport shared_text\n' > "$conf/hooks/ok.sh"
echo "print(2)" > "$conf/hooks/near.py"
echo "print(3)" > "$conf/hooks/shared_text.py"
echo "print(4)" > "$conf/hooks/unused.py"
printf '#!/bin/sh\ncaffeinate -i sleep 1\n' > "$conf/hooks/mac.sh"
printf '#!/bin/sh\necho x >> "$HOME/dev/log.txt"\n' > "$conf/hooks/outside.sh"
echo "print(1)" > "$conf/dep/tool.py"
echo "KEY=dep-secret-zzz" > "$conf/dep/.env.local"
echo x > "$conf/dep/manual.pdf"
echo x > "$conf/dep/.venv/bin/python"
echo "DB_PASSWORD=hunter2-zzz" > "$HOME/secrets/db.env"
jq -n --arg abs "$conf" '{
  env: {SECRET_THING: "value-zzz"},
  hooks: {
    PreToolUse: [
      {matcher: "Bash", hooks: [{type: "command", command: "bash ~/.claude/hooks/ok.sh"}, {type: "command", command: "bash ~/.claude/hooks/mac.sh"}]},
      {matcher: "AskUserQuestion", hooks: [{type: "command", command: "echo no >&2; exit 2"}]}
    ],
    Stop: [{hooks: [{type: "command", command: ($abs + "/hooks/outside.sh")}, {type: "command", command: "[ -x \"${HOME-}/.other/hook.sh\" ] && \"${HOME-}/.other/hook.sh\""}]}]
  },
  pluginConfigs: {"sin-flow@test": {options: {chat_language: "uk", handoff: "tmux", workspace: "/x/ws.sh", memory_floor: 25, cloud_rules: "claude-md", reviews_dir: "~/elsewhere"}}}
}' > "$conf/settings.json"
printf -- '---\nkey: demo\nrepo.slug: o/demo\ncloud.services: fakedb\nsources.db.kind: postgres\nsources.db.env_file: ~/secrets/db.env\n---\n' > "$FLOW_HOME/profiles/demo/profile.md"
printf '/*\n!/.gitignore\n!/work/\n!/profiles/\n' > "$FLOW_HOME/.gitignore"
printf 'role\tlevel\tmodel\teffort\n' > "$FLOW_HOME/models.tsv"
git -C "$FLOW_HOME" init -q -b main

report=$(sin-flow-cloud home --key demo)
gen="$FLOW_HOME/cloud/home"
is_file "a rule is copied" "$gen/rules/a.md"
no_file "a rule with an email address stays out" "$gen/rules/mail.md"
has "the report says why" "$report" "out rules/mail.md: holds an email address"
no_file "a rule of exclude.txt stays out" "$gen/rules/skip.md"
has "the report gives the reason of exclude.txt" "$report" "out rules/skip.md: about the local machine"
is_file "a portable hook is copied" "$gen/hooks/ok.sh"
is_file "a file that a kept hook names is copied" "$gen/hooks/near.py"
is_file "a module that a kept hook imports is copied" "$gen/hooks/shared_text.py"
no_file "a file that no kept hook names stays out" "$gen/hooks/unused.py"
no_file "a hook with a local command stays out" "$gen/hooks/mac.sh"
has "the report names the local command" "$report" "needs the local command caffeinate"
no_file "a hook that writes outside the config folder stays out" "$gen/hooks/outside.sh"
has "the report names the outside path" "$report" "names a path outside the config folder: ~/dev"
has "an inline hook of another tool stays out" "$report" "names a path outside the config folder: ~/.other"
is_file "the folder that a kept hook needs is copied" "$gen/dep/tool.py"
no_file "a venv is not copied" "$gen/dep/.venv"
no_file "a file with a secret name is not copied" "$gen/dep/.env.local"
no_file "a pdf is not copied" "$gen/dep/manual.pdf"
settings=$(cat "$gen/settings.json")
expect() { [ "$2" = "$3" ] && ok || fail "$1: want [$2], got [$3]"; }
expect "the kept hooks" 'bash ~/.claude/hooks/ok.sh|echo no >&2; exit 2' "$(jq -r '[.hooks[][] .hooks[].command] | sort | join("|")' <<<"$settings")"
expect "the matcher stays" "AskUserQuestion,Bash" "$(jq -r '[.hooks.PreToolUse[].matcher] | sort | join(",")' <<<"$settings")"
expect "attribution is off" '{"commit":"","pr":"","sessionUrl":false}' "$(jq -c .attribution <<<"$settings")"
expect "the cloud values of the options" "cloud git 0 off uk null" "$(jq -r '.pluginConfigs["sin-flow@sin-flow"].options | "\(.handoff) \(.workspace) \(.memory_floor) \(.limit_guard) \(.chat_language) \(.reviews_dir)"' <<<"$settings")"
lacks "no env value is copied" "$(cat "$gen"/settings.json "$gen"/cloud.env "$FLOW_HOME/cloud/home.report")" "value-zzz"
has "the env names are reported" "$report" "names these variables: SECRET_THING"
has "the env file of a source is named" "$report" "secret sources.db.env_file ($HOME/secrets/db.env): not copied. Variables: DB_PASSWORD"
has "the report says where the variable must be" "$report" "set each variable as an environment variable of the cloud environment"
if grep -rq 'hunter2-zzz\|dep-secret-zzz' "$FLOW_HOME/cloud"; then fail "a secret value is in the generated tree"; fi
lacks "no secret value in the report" "$report" "hunter2-zzz"
ok
has "the cloud folder is not ignored" "$(cat "$FLOW_HOME/.gitignore")" '!/cloud/'
is_file "the bootstrap is copied" "$FLOW_HOME/cloud/bootstrap.sh"
is_file "the model grid of the user is copied" "$FLOW_HOME/cloud/models.tsv"
has "the rules switch is recorded" "$(cat "$gen/cloud.env")" "FLOW_CLOUD_RULES=claude-md"

sin-flow-cloud home --key demo --check && ok || fail "check: a fresh copy must pass"
cp "$conf/settings.json" "$scratch/settings.keep"
jq '.attribution = {commit: "", pr: ""}' "$scratch/settings.keep" > "$conf/settings.json"
expect "a copy that differs is written with --fresh" "the cloud copy of the rules, the hooks and the options is new" "$(sin-flow-cloud home --key demo --fresh; echo x >> "$conf/rules/a.md"; sin-flow-cloud home --key demo --fresh)"
expect "attribution that is off for commits is off for the session link" false "$(jq -r .attribution.sessionUrl "$gen/settings.json")"
[ -z "$(sin-flow-cloud home --key demo --fresh)" ] && [ ! -e "$FLOW_HOME/.autosave.lock" ] && ok || fail "an equal copy prints nothing and leaves no lock"
before=$(cd "$gen" && find . -type f -exec cksum {} + | sort)
unchanged() { expect "$1: the good copy stays" "$before" "$(cd "$gen" && find . -type f -exec cksum {} + | sort)"; [ -z "$(find "$FLOW_HOME/cloud" -maxdepth 1 -name '.swap*')" ] && [ ! -e "$FLOW_HOME/.autosave.lock" ] && ok || fail "$1: a rest stays behind"; }
echo '{"hooks": ' > "$conf/settings.json"
if sin-flow-cloud home --key demo --fresh >/dev/null 2>&1; then fail "a broken settings.json must fail"; fi
unchanged "a broken settings.json"
cp "$scratch/settings.keep" "$conf/settings.json"
echo "# Rule C" > "$conf/rules/c.md"
mkdir -p "$scratch/badcp"
real_cp=$(command -v cp)
for bad in '*/rules/c.md*' '*/.swap*/new*'; do
  printf '#!/bin/sh\ncase "$*" in %s) exit 1 ;; esac\nexec %s "$@"\n' "$bad" "$real_cp" > "$scratch/badcp/cp"
  chmod +x "$scratch/badcp/cp"
  if PATH="$scratch/badcp:$PATH" sin-flow-cloud home --key demo --fresh >/dev/null 2>&1; then fail "a failed copy of $bad must fail"; fi
  unchanged "a failed copy of $bad"
done
printf '#!/bin/sh\ncase "$1" in */.swap*/new) exit 1 ;; esac\nexec %s "$@"\n' "$(command -v mv)" > "$scratch/badcp/mv"
chmod +x "$scratch/badcp/mv"
rm "$scratch/badcp/cp"
if PATH="$scratch/badcp:$PATH" sin-flow-cloud home --key demo --fresh >/dev/null 2>&1; then fail "a failed move must fail"; fi
unchanged "a failed move"
rm "$conf/rules/c.md"
cp "$scratch/settings.keep" "$conf/settings.json"
echo "# Rule A: tag each claim" > "$conf/rules/a.md"
echo "# Rule B" > "$conf/rules/b.md"
if sin-flow-cloud home --key demo --check; then fail "check: a new rule must make the copy stale"; fi
ok
sin-flow-cloud home --key demo >/dev/null

mkdir -p "$scratch/tool/bin"
printf '#!/bin/sh\necho stub-profile\n' > "$scratch/tool/bin/sin-flow-profile"
printf '#!/bin/sh\necho stub-gh-wrapper "$@"\n' > "$scratch/tool/bin/sin-flow-gh"
chmod +x "$scratch/tool/bin/"*
git -C "$scratch/tool" init -q -b main
git -C "$scratch/tool" add -A
git -C "$scratch/tool" commit -q -m tool
sed -i.bak "s#^FLOW_CLOUD_PLUGIN=.*#FLOW_CLOUD_PLUGIN=account#; s#^FLOW_CLOUD_PLUGIN_SOURCE=.*#FLOW_CLOUD_PLUGIN_SOURCE=$scratch/tool#" "$gen/cloud.env"
rm "$gen/cloud.env.bak"
git -C "$FLOW_HOME" add -A
git -C "$FLOW_HOME" commit -q -m notes
git clone -q "$FLOW_HOME" "$scratch/vm/work/notes"
git init -q -b main "$scratch/vm/work/demo"
git -C "$scratch/vm/work/demo" remote add origin "http://proxy@127.0.0.1:9/git/o/demo"
mkdir -p "$scratch/vmbin" "$scratch/realbin"
printf '#!/bin/sh\necho real-gh "$@"\n' > "$scratch/realbin/gh"
printf '#!/bin/sh\necho "$@" >> %s/service.calls\n' "$scratch" > "$scratch/realbin/service"
chmod +x "$scratch/realbin/"*
machome="$scratch/Users/someone"
boot() {
  (cd "$scratch/vm/work" && env -u CLAUDE_CONFIG_DIR -u FLOW_HOME HOME="$scratch/vm/root" CLAUDE_CODE_REMOTE=true CLAUDE_CODE_REMOTE_SESSION_ID=session_9 \
    FLOW_CLOUD_BIN_DIR="$scratch/vmbin" PATH="$scratch/vmbin:$scratch/realbin:/usr/bin:/bin:/usr/sbin:/sbin:$(dirname "$(command -v jq)"):$(dirname "$(command -v git)")" \
    bash notes/cloud/bootstrap.sh --key demo --id 12-3 --stage exec --notes-branch cloud/demo/12-3/t1 --product-name demo \
      --mac-home "$machome" --mac-flow "$machome/.claude/sin-flow" --mac-repo "$machome/dev/demo-wt")
}
mkdir -p "$scratch/vm/root"
out=$(boot)
vm="$scratch/vm/root/.claude"
is_file "bootstrap: the rules are in the session home" "$vm/rules/a.md"
is_file "bootstrap: the hooks are in the session home" "$vm/hooks/ok.sh"
[ -x "$vm/hooks/ok.sh" ] && ok || fail "bootstrap: the hook is not executable"
is_file "bootstrap: the plan resolves through the path of the local machine" "$machome/.claude/sin-flow/work/demo/12-3/../../../profiles/demo/profile.md"
expect "bootstrap: the checkout path of the local machine is the product clone" "$scratch/vm/work/demo" "$(cd "$machome/dev/demo-wt" && pwd -P)"
expect "bootstrap: the flow home is the notes clone" "$scratch/vm/work/notes" "$(cd "$vm/sin-flow" && pwd -P)"
expect "bootstrap: the reviews folder is in the notes" "$vm/sin-flow/work/demo/reviews" "$(jq -r '.pluginConfigs["sin-flow@sin-flow"].options.reviews_dir' "$vm/settings.json")"
expect "bootstrap: the plugin options resolve from the session home" cloud "$(HOME="$scratch/vm/root" env -u CLAUDE_CONFIG_DIR -u FLOW_HOME sin-flow-profile user handoff)"
expect "bootstrap: the notes branch" "cloud/demo/12-3/t1" "$(git -C "$scratch/vm/work/notes" branch --show-current)"
has "bootstrap: the state file" "$(cat "$vm/sin-flow-cloud.env")" "FLOW_CLOUD_WORK=$vm/sin-flow/work/demo/12-3"
has "bootstrap: the account mode clones the plugin when the session does not have it" "$out" "plugin: clone $vm/skills/sin-flow"
is_file "bootstrap: a clone gets its tools on PATH" "$scratch/vmbin/sin-flow-profile"
has "bootstrap: the gh shim is active" "$out" "gh shim: on"
expect "bootstrap: gh goes through the wrapper" "stub-gh-wrapper pr view" "$(PATH="$scratch/vmbin:$scratch/realbin:/usr/bin:/bin" gh pr view)"
has "bootstrap: the shim keeps the real gh" "$(cat "$scratch/vmbin/gh")" "SIN_FLOW_GH_REAL=$scratch/realbin/gh"
has "bootstrap: the service of the profile starts" "$(cat "$scratch/service.calls")" "fakedb start"
has "bootstrap: prints the rules" "$out" "# Rule A: tag each claim"
has "bootstrap: claude-md mode joins the rules" "$(cat "$vm/CLAUDE.md")" "# Rule A: tag each claim"
is_file "bootstrap: the report goes to the work folder" "$vm/sin-flow/work/demo/12-3/cloud/bootstrap.report"
git -C "$FLOW_HOME" cat-file -e refs/heads/cloud/demo/12-3/t1-boot:work/demo/12-3/cloud/bootstrap.report && ok || fail "bootstrap: the boot mark is not on the remote"
is_file "bootstrap: the model grid of the user" "$scratch/vm/work/notes/models.tsv"
boot >/dev/null
expect "bootstrap: a second run joins the rules once" 1 "$(grep -c '^# Rule A: tag each claim$' "$vm/CLAUDE.md")"

printf '#!/bin/sh\nwhile read old new ref; do case "$ref" in *-boot) exit 1 ;; esac; done\n' > "$FLOW_HOME/.git/hooks/pre-receive"
chmod +x "$FLOW_HOME/.git/hooks/pre-receive"
git -C "$FLOW_HOME" config receive.denyCurrentBranch ignore
echo changed >> "$scratch/vm/work/notes/work/demo/12-3/progress.md"
git -C "$scratch/vm/work/notes" add -A
out=$(boot)
has "bootstrap: a refused boot mark push is said in the report" "$out" "notes: the boot mark was not pushed"
rm "$FLOW_HOME/.git/hooks/pre-receive"
has "bootstrap: a clone with another name says which path the hooks know" "$out" "Write each note through the path $vm/sin-flow/work/"
lacks "bootstrap: a task that runs in the cloud gets no STOP" "$out" "STOP."
git -C "$FLOW_HOME" branch cloud/demo/12-3/t1-off
rc=0
out=$(boot) || rc=$?
expect "bootstrap: a task that went back stops" 4 "$rc"
has "bootstrap: it says so" "$out" "STOP. This task went back to the local machine."
lacks "bootstrap: a stopped session gets no rules" "$out" "## Rules of the user"
git -C "$FLOW_HOME" branch -q -D cloud/demo/12-3/t1-off
mkdir -p "$vm/dep/.venv/bin"
echo spacy > "$vm/dep/requirements.cloud.txt"
printf '#!/bin/sh\n' > "$vm/dep/.venv/bin/python"
chmod +x "$vm/dep/.venv/bin/python"
has "bootstrap: an environment that the setup script made is kept" "$(boot)" "venv: dep:kept"
cat > "$scratch/realbin/python3" <<'STUB'
#!/bin/sh
[ "$1 $2 $3" = "-m venv --clear" ] || exit 1
echo "$4" >> "$(dirname "$0")/../venv.calls"
[ ! -L "$4" ] || { find "$4/" -mindepth 1 -delete; echo "Error: Unable to create directory '$4'"; exit 1; }
mkdir -p "$4/bin"
printf '#!/bin/sh\n' > "$4/bin/python"
cp "$4/bin/python" "$4/bin/pip"
[ ! -f "$(dirname "$0")/../pip.fail" ] || echo "exit 1" >> "$4/bin/pip"
chmod +x "$4/bin/python" "$4/bin/pip"
STUB
chmod +x "$scratch/realbin/python3"
has "bootstrap: the same requirements keep the environment" "$(boot)" "venv: dep:kept"
[ ! -f "$scratch/venv.calls" ] && ok || fail "bootstrap: the same requirements made the environment again"
echo spacy-2 > "$vm/dep/requirements.cloud.txt"
has "bootstrap: changed requirements make the environment again" "$(boot)" "venv: dep:ok"
expect "bootstrap: the environment is made one time" "$vm/dep/.venv" "$(cat "$scratch/venv.calls")"
has "bootstrap: the new environment is kept" "$(boot)" "venv: dep:kept"
rm "$vm/dep/.venv/requirements.sum"
printf '#!/bin/sh\nexit 1\n' > "$vm/dep/.venv/bin/python"
has "bootstrap: an environment of the setup script that does not fit is made again" "$(boot)" "venv: dep:ok"
linked="$scratch/vm/opt/env"
link_env() {
  rm -rf "$vm/dep/.venv" "$linked"
  mkdir -p "$linked/bin"
  printf '#!/bin/sh\nexit 1\n' > "$linked/bin/python"
  chmod +x "$linked/bin/python"
  ln -s "$linked" "$vm/dep/.venv"
}
link_env
has "bootstrap: a linked environment that does not fit is made again" "$(boot)" "venv: dep:ok"
[ -d "$vm/dep/.venv" ] && [ ! -L "$vm/dep/.venv" ] && ok || fail "bootstrap: the new environment is not in the real path"
is_file "bootstrap: the folder behind the link stays" "$linked/bin/python"
has "bootstrap: the environment in the real path is kept" "$(boot)" "venv: dep:kept"
link_env
touch "$scratch/pip.fail"
has "bootstrap: a failed install after a removed link is said in the report" "$(boot)" "venv: dep:failed"
is_file "bootstrap: a failed install keeps the folder behind the link" "$linked/bin/python"

echo "cloud-home: $cases cases ok"
