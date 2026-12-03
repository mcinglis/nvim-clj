#!/usr/bin/env bash
# Tests for scripts/install-tools.sh integrity checks (downloads tree-sitter,
# ~8 MB, from GitHub).
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/nvim-clj-install.XXXXXX")
trap 'rm -rf "$T"' EXIT

pass=0; fail=0; n=0
ok() { n=$((n + 1)); pass=$((pass + 1)); echo "ok $n - $1"; }
not_ok() { n=$((n + 1)); fail=$((fail + 1)); echo "not ok $n - $1"; shift; for l in "$@"; do printf '#   %s\n' "$l"; done; }

out=$("$REPO/scripts/install-tools.sh" --prefix "$T/good" --only tree-sitter 2>&1); st=$?
if [ $st -eq 0 ] && "$T/good/bin/tree-sitter" --version >/dev/null 2>&1; then ok "installs a verified tool"; else not_ok "installs a verified tool" "$out"; fi

out=$("$REPO/scripts/install-tools.sh" --prefix "$T/good" --only tree-sitter 2>&1); st=$?
if [ $st -eq 0 ] && grep -q 'already installed' <<<"$out"; then ok "is idempotent"; else not_ok "is idempotent" "$out"; fi

sed -E 's/^(SHA256_tree_sitter_[a-z]+_[a-z0-9_]+=)./\10/' "$REPO/versions.env" > "$T/tampered.env"
out=$("$REPO/scripts/install-tools.sh" --prefix "$T/bad" --only tree-sitter --versions "$T/tampered.env" 2>&1); st=$?
if [ $st -ne 0 ] && grep -q 'checksum mismatch' <<<"$out" && [ ! -e "$T/bad/bin/tree-sitter" ]; then
  ok "refuses a download whose checksum does not match"
else
  not_ok "refuses a download whose checksum does not match" "$out"
fi

grep -v '^SHA256_tree_sitter' "$REPO/versions.env" > "$T/unpinned.env"
out=$("$REPO/scripts/install-tools.sh" --prefix "$T/bad2" --only tree-sitter --versions "$T/unpinned.env" 2>&1); st=$?
if [ $st -ne 0 ] && grep -q 'no checksum pinned' <<<"$out"; then ok "refuses unpinned downloads by default"; else not_ok "refuses unpinned downloads by default" "$out"; fi

out=$("$REPO/scripts/install-tools.sh" --prefix "$T/x" --only emacs 2>&1); st=$?
if [ $st -ne 0 ] && grep -q 'unknown component' <<<"$out"; then ok "rejects unknown components"; else not_ok "rejects unknown components" "$out"; fi

echo "# passed $pass, failed $fail"
[ "$fail" -eq 0 ]
