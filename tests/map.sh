#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$scratch/bin"
cat > "$scratch/bin/sin-flow-profile" <<'STUB'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "demo get qa.map") [ -n "${MAPKEY:-}" ] && printf '%s\n' "$MAPKEY" || exit 1 ;;
  "demo dir ") echo /profiles/demo ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/bin/sin-flow-profile"
export PATH="$scratch/bin:$PATH"
map="$root/bin/sin-flow-map"

repo="$scratch/repo"
mkdir -p "$repo/app/billing" "$repo/app/users"
touch "$repo/app/billing/invoice.rb" "$repo/app/users/user.rb" "$repo/README.md"
git -C "$repo" init -q
git -C "$repo" add -A

file="$scratch/feature-map.md"
"$map" init "$file"
[ "$(grep -c '^| feature ' "$file")" = 1 ] || fail "init: header missing"
head -1 "$file" | grep -q '^# ' || fail "init: title missing"
echo "keep" >> "$file"
"$map" init "$file"
[ "$(grep -c '^| feature ' "$file")" = 1 ] || fail "init: header written twice"
tail -1 "$file" | grep -qx keep || fail "init changed a file that exists"

good='| Billing | Customers pay invoices | admin, user | /billing | app/billing/** | #12 | 2026-01-15 |
| Users | Account pages | user | /users | app/users/*.rb README.md | #3 | 2026-02-28 |'

write_map() {
  "$map" init "$scratch/m.md" 2>/dev/null || true
  { printf '# Feature map\n\n| feature | behaviour | roles | entry | globs | tickets | updated |\n|---|---|---|---|---|---|---|\n'; printf '%s\n' "$1"; } > "$scratch/m.md"
}

write_map "$good"
out=$("$map" check "$scratch/m.md" "$repo") || fail "check: valid map failed: $out"
[ "$out" = "MAP ok: 2 features" ] || fail "check: got $out"

write_map '| Billing | Customers pay | admin | /billing | app/billing/** | #12 |'
out=$("$map" check "$scratch/m.md" "$repo") && fail "check: six cells passed"
grep -q '^MAP Billing: 6 cells' <<<"$out" || fail "check six cells: got $out"

write_map '| Billing |  | admin | /billing | app/billing/** | #12 | 2026-01-15 |'
out=$("$map" check "$scratch/m.md" "$repo") && fail "check: empty cell passed"
grep -q '^MAP Billing: empty cell: behaviour' <<<"$out" || fail "check empty cell: got $out"

write_map '| Billing | Pay | admin | /billing | app/billing/** | #12 | 2026-13-40 |'
out=$("$map" check "$scratch/m.md" "$repo") && fail "check: wrong date passed"
grep -q '^MAP Billing: updated' <<<"$out" || fail "check date: got $out"

write_map '| Billing | Pay | admin | /billing | app/ghost/** | #12 | 2026-01-15 |'
out=$("$map" check "$scratch/m.md" "$repo") && fail "check: dead glob passed"
grep -q "^MAP Billing: glob 'app/ghost/\*\*' matches no file" <<<"$out" || fail "check glob: got $out"

write_map "$good"
printf '%s\n' app/billing/invoice.rb docs/x.md > "$scratch/files.txt"
out=$("$map" touch "$scratch/m.md" "$scratch/files.txt")
[ "$out" = Billing ] || fail "touch: expected only Billing, got $out"
printf '%s\n' README.md > "$scratch/files.txt"
out=$("$map" touch "$scratch/m.md" "$scratch/files.txt")
[ "$out" = Users ] || fail "touch: expected only Users, got $out"
printf '%s\n' docs/x.md > "$scratch/files.txt"
out=$("$map" touch "$scratch/m.md" "$scratch/files.txt")
[ -z "$out" ] || fail "touch: expected nothing, got $out"

mkdir -p "$repo/app/billing/pdf"
touch "$repo/app/billing/pdf/render.rb"
git -C "$repo" add -A
write_map "$good"
out=$(cd "$repo" && "$map" check "$scratch/m.md" "$repo") || fail "check from the checkout: a glob was expanded by the shell: $out"
printf '%s\n' app/billing/pdf/render.rb > "$scratch/files.txt"
out=$(cd "$repo" && "$map" touch "$scratch/m.md" "$scratch/files.txt")
[ "$out" = Billing ] || fail "touch from the checkout: expected Billing, got $out"

out=$(MAPKEY=on "$map" path demo)
[ "$out" = /profiles/demo/feature-map.md ] || fail "path on: got $out"
out=$(MAPKEY=/abs/map.md "$map" path demo)
[ "$out" = /abs/map.md ] || fail "path absolute: got $out"
"$map" path demo >/dev/null 2>&1 && fail "path: no key exited 0"

echo "map: all cases pass"
