#!/usr/bin/env bash
# Tests `nvim-clj --local` from a completely empty HOME: it must link the
# config, install missing tools (verified downloads), bootstrap plugins with
# vim.pack and pass the same integration suite as the container.
#
#   test/local_mode_test.sh            (needs network access to GitHub)
set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/nvim-clj-local.XXXXXX")
T=$(cd "$T" && pwd -P)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME NVIM_APPNAME
# Hide any nvim/clojure tools from the system so everything is installed fresh.
if [ "${NVIM_CLJ_TEST_KEEP_PATH:-0}" != 1 ]; then
  export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
fi

pass=0; fail=0; n=0
ok() { n=$((n + 1)); pass=$((pass + 1)); echo "ok $n - $1"; }
not_ok() { n=$((n + 1)); fail=$((fail + 1)); echo "not ok $n - $1"; shift; for l in "$@"; do printf '#   %s\n' "$l"; done; }

cd "$REPO" || exit 1
start=$(date +%s)
out=$(./nvim-clj --local --headless +qall 2>&1); st=$?
secs=$(( $(date +%s) - start ))
data=$HOME/.local/share/nvim-clj
if [ $st -eq 0 ] && [ -x "$data/tools/bin/nvim" ] && [ -x "$data/tools/bin/clojure-lsp" ] \
  && [ -d "$data/site/pack/core/opt/conjure" ] && [ -L "$HOME/.config/nvim-clj" ]; then
  ok "first run bootstraps tools, config link and plugins (${secs}s)"
else
  not_ok "first run bootstraps tools, config link and plugins" "status=$st" "$out"
fi

start=$(date +%s)
out=$(./nvim-clj --local --headless +qall 2>&1); st=$?
secs=$(( $(date +%s) - start ))
if [ $st -eq 0 ] && ! grep -q 'installing' <<<"$out"; then
  ok "second run installs nothing (${secs}s)"
else
  not_ok "second run installs nothing" "$out"
fi

out=$(./nvim-clj --local --headless "+lua require('nvim_clj.treesitter').install_sync()" +qall 2>&1); st=$?
if [ $st -eq 0 ] && [ -f "$data/site/parser/clojure.so" ]; then
  ok "tree-sitter parsers compile locally"
else
  not_ok "tree-sitter parsers compile locally" "$out"
fi

out=$(NVIM_CLJ_USER_DIR="$REPO/test/fixtures/user" ./nvim-clj --local --headless -c 'luafile test/nvim/run.lua' 2>&1); st=$?
if [ $st -eq 0 ]; then
  ok "integration suite passes in local mode ($(grep '^# passed' <<<"$out"))"
else
  not_ok "integration suite passes in local mode" "$out"
fi

out=$(./nvim-clj --local --doctor 2>&1); st=$?
if [ $st -eq 0 ] && grep -q 'mode: local' <<<"$out"; then ok "--local --doctor is clean"; else not_ok "--local --doctor is clean" "$out"; fi

out=$(./nvim-clj --doctor --local 2>&1); st=$?
if [ $st -eq 0 ] && grep -q 'mode: local' <<<"$out"; then ok "flag order does not matter (--doctor --local)"; else not_ok "flag order does not matter (--doctor --local)" "$out"; fi

out=$(./nvim-clj --local --exec bb -e '(+ 1 2)' 2>&1); st=$?
if [ $st -eq 0 ] && [ "$(tail -1 <<<"$out")" = 3 ]; then ok "--local --exec runs installed tools"; else not_ok "--local --exec runs installed tools" "$out"; fi

echo "# passed $pass, failed $fail"
[ "$fail" -eq 0 ]
