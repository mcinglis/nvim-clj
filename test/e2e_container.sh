#!/usr/bin/env bash
# End-to-end tests of the image through the launcher. Run as a normal user
# (not root) to exercise uid mapping and the read-only /opt install.
#
#   NVIM_CLJ_IMAGE=nvim-clj:test test/e2e_container.sh
#
# Needs docker or podman, and tmux for the interactive (TUI) tests.
set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
LAUNCHER="$REPO/nvim-clj"
export NVIM_CLJ_IMAGE=${NVIM_CLJ_IMAGE:-nvim-clj:test}
ENGINE=${NVIM_CLJ_ENGINE:-$(command -v docker || command -v podman)}

T=$(mktemp -d "${TMPDIR:-/tmp}/nvim-clj-e2e.XXXXXX")
T=$(cd "$T" && pwd -P)
export XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache"
HOST_REPL=""
CHECKOUT_IMAGE=nvim-clj:e2e-checkout
cleanup() {
  [ -n "$HOST_REPL" ] && "$ENGINE" rm -f "$HOST_REPL" >/dev/null 2>&1
  "$ENGINE" rmi -f "$CHECKOUT_IMAGE" >/dev/null 2>&1
  command -v tmux >/dev/null 2>&1 && tmux kill-session -t nvim-clj-e2e 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT

pass=0; fail=0; n=0
ok() { n=$((n + 1)); pass=$((pass + 1)); echo "ok $n - $1"; }
not_ok() { n=$((n + 1)); fail=$((fail + 1)); echo "not ok $n - $1"; shift; for l in "$@"; do printf '#   %s\n' "$l"; done; }
skip() { n=$((n + 1)); echo "ok $n - $1 # SKIP $2"; }

# A small project to work in.
P="$T/project"
mkdir -p "$P/src/demo"
cp -R "$REPO/test/fixtures/bb-app/." "$P/"
printf '(ns demo.core)\n\n(defn answer [] (str "the answer is " (* 6 7)))\n\n(answer)\n' > "$P/src/demo/core.clj"
git -C "$P" init -q

# --- tool versions -----------------------------------------------------------
out=$(cd "$P" && "$LAUNCHER" --version 2>&1)
if grep -q '^NVIM v0.12' <<<"$out" && grep -q 'clojure-lsp' <<<"$out" && grep -q 'babashka' <<<"$out"; then
  ok "--version lists the bundled tools"
else
  not_ok "--version lists the bundled tools" "$out"
fi

# --- health ------------------------------------------------------------------
out=$(cd "$P" && "$LAUNCHER" --doctor 2>&1); st=$?
if [ $st -eq 0 ] && grep -q 'started without errors' <<<"$out"; then ok "--doctor is clean"; else not_ok "--doctor is clean" "$out"; fi

# --- file ownership ----------------------------------------------------------
(cd "$P" && "$LAUNCHER" --exec touch created-in-container >/dev/null 2>&1)
owner=$(stat -c %u "$P/created-in-container" 2>/dev/null || stat -f %u "$P/created-in-container")
if [ "$owner" = "$(id -u)" ]; then ok "files created in the project belong to you"; else not_ok "files created in the project belong to you" "owner uid=$owner, expected $(id -u)"; fi

# --- persistent state ---------------------------------------------------------
(cd "$P" && "$LAUNCHER" --headless src/demo/core.clj '+normal! G' +wqall >/dev/null 2>&1)
if [ -f "$XDG_STATE_HOME/nvim-clj-container/nvim-clj/shada/main.shada" ]; then
  ok "editor state (shada) persists on the host"
else
  not_ok "editor state (shada) persists on the host" "$(find "$XDG_STATE_HOME" 2>/dev/null)"
fi

# --- the image works without network -----------------------------------------
out=$(cd "$P" && NVIM_CLJ_NETWORK=none "$LAUNCHER" --headless \
  "+lua local ok = #require('nvim_clj.util').errors == 0 and #require('nvim_clj.plugins').missing() == 0; io.stdout:write(ok and 'OFFLINE_OK' or 'OFFLINE_FAIL')" +qall 2>&1)
if grep -q OFFLINE_OK <<<"$out"; then ok "starts with --network none (nothing downloaded at runtime)"; else not_ok "starts with --network none (nothing downloaded at runtime)" "$out"; fi

# --- REPL outside the editor container (host networking, Linux) --------------
if [ "$(uname -s)" = Linux ]; then
  port=$((20000 + RANDOM % 20000))
  HOST_REPL=$("$ENGINE" run -d --network host --user "$(id -u):$(id -g)" "$NVIM_CLJ_IMAGE" --exec bb nrepl-server "127.0.0.1:$port")
  for _ in $(seq 1 50); do
    (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break
    sleep 0.2
  done
  echo "$port" > "$P/.nrepl-port"
  cat > "$T/eval.lua" <<'EOF'
vim.cmd.edit('src/demo/core.clj')
local buf, result = vim.api.nvim_get_current_buf(), nil
vim.api.nvim_buf_call(buf, function()
  require('conjure.eval')['eval-str']({ code = '(+ 40 2)', origin = 'e2e', ['on-result'] = function(r) result = r end })
end)
vim.wait(20000, function() return result ~= nil end, 100)
io.stdout:write('RESULT=' .. vim.trim(tostring(result)) .. '\n')
vim.cmd('qall!')
EOF
  cp "$T/eval.lua" "$P/.eval.lua"
  out=$(cd "$P" && "$LAUNCHER" --headless -c 'luafile .eval.lua' 2>&1)
  if grep -q 'RESULT=42' <<<"$out"; then
    ok "Conjure in the editor reaches an nREPL started outside it (.nrepl-port)"
  else
    not_ok "Conjure in the editor reaches an nREPL started outside it (.nrepl-port)" "$out"
  fi
  rm -f "$P/.nrepl-port" "$P/.eval.lua"
else
  skip "Conjure reaches an external nREPL" "host networking is Linux-only"
fi

# --- working from a checkout ---------------------------------------------------
# A copy of this checkout (so edits stay out of the real one) with its own
# image tag. Pass sandbox-specific build flags with NVIM_CLJ_BUILD_ARGS.
C="$T/checkout"
mkdir -p "$C"
(cd "$REPO" && tar cf - --exclude=.git .) | (cd "$C" && tar xf -)
dev() { (cd "$P" && env -u NVIM_CLJ_IMAGE NVIM_CLJ_LOCAL_IMAGE="$CHECKOUT_IMAGE" "$C/nvim-clj" "$@" 2>&1); }

out=$(dev --exec true); st=$?
if [ $st -eq 0 ] && grep -q "building $CHECKOUT_IMAGE" <<<"$out"; then
  ok "checkout: the first run builds the local image"
else
  not_ok "checkout: the first run builds the local image" "$out"
fi
out=$(dev --exec true); st=$?
if [ $st -eq 0 ] && ! grep -q building <<<"$out"; then ok "checkout: later runs reuse it"; else not_ok "checkout: later runs reuse it" "$out"; fi

printf "\nvim.g.nvim_clj_live_edit = 'yes'\n" >> "$C/config/lua/nvim_clj/keymaps.lua"
out=$(dev --headless "+lua io.stdout:write('LIVE=' .. tostring(vim.g.nvim_clj_live_edit))" +qall); st=$?
if [ $st -eq 0 ] && grep -q 'LIVE=yes' <<<"$out" && ! grep -q building <<<"$out"; then
  ok "checkout: config edits apply on the next start, without a rebuild"
else
  not_ok "checkout: config edits apply on the next start, without a rebuild" "$out"
fi

printf '\n# e2e: change a build input\n' >> "$C/docker/entrypoint.sh"
out=$(dev --exec true); st=$?
if [ $st -eq 0 ] && grep -q 'build inputs changed' <<<"$out" && grep -q "building $CHECKOUT_IMAGE" <<<"$out"; then
  ok "checkout: changing a build input rebuilds the image"
else
  not_ok "checkout: changing a build input rebuilds the image" "$out"
fi

# Adding a plugin: the image is rebuilt with it, and the editor (running as
# you, with the checkout's config mounted) records it in the checkout's lockfile.
awk -v add="  { src = 'https://github.com/tpope/vim-surround', version = 'v2.2' }," \
  '{ print } /nvim-mini\/mini\.nvim/ { print add }' "$C/config/lua/nvim_clj/plugins.lua" > "$T/plugins.lua" \
  && mv "$T/plugins.lua" "$C/config/lua/nvim_clj/plugins.lua"
out=$(dev --headless "+lua io.stdout:write('ERRORS=' .. #require('nvim_clj.util').errors .. ' CS=' .. vim.fn.maparg('cs', 'n'))" +qall); st=$?
if [ $st -eq 0 ] && grep -q "building $CHECKOUT_IMAGE" <<<"$out" && grep -q 'ERRORS=0 CS=<Plug>Csurround' <<<"$out" \
  && grep -q '"vim-surround"' "$C/config/nvim-pack-lock.json"; then
  ok "checkout: adding a plugin rebuilds, loads it, and records it in the checkout's lockfile"
else
  not_ok "checkout: adding a plugin rebuilds, loads it, and records it in the checkout's lockfile" "$out" "$(cat "$C/config/nvim-pack-lock.json")"
fi

# --- interactive TUI ----------------------------------------------------------
if command -v tmux >/dev/null 2>&1; then
  screen() { tmux capture-pane -p -t nvim-clj-e2e; }
  wait_screen() { # pattern, seconds
    local _i
    for _i in $(seq 1 $(($2 * 5))); do
      screen | grep -q -- "$1" && return 0
      sleep 0.2
    done
    return 1
  }
  tmux new-session -d -s nvim-clj-e2e -x 120 -y 30 \
    "cd '$P' && XDG_STATE_HOME='$XDG_STATE_HOME' XDG_CACHE_HOME='$XDG_CACHE_HOME' NVIM_CLJ_IMAGE='$NVIM_CLJ_IMAGE' '$LAUNCHER' src/demo/core.clj; echo NVIM_EXITED; sleep 30"
  if wait_screen '(defn answer' 30 && wait_screen 'core.clj' 5; then
    ok "TUI opens the file in a terminal"
  else
    not_ok "TUI opens the file in a terminal" "$(screen)"
  fi
  # Evaluate the buffer with Conjure (,eb): defines `answer` and calls it.
  # There is no .nrepl-port here, so Conjure starts its babashka auto REPL when
  # the file opens; give it a human-sized moment to listen (Conjure does not
  # retry a refused first connection; the next eval would reconnect).
  sleep 2
  tmux send-keys -t nvim-clj-e2e Escape ',eb'
  if wait_screen '"the answer is 42"' 30; then
    ok "evaluating the buffer with ,eb shows the result (babashka auto REPL)"
  else
    not_ok "evaluating the buffer with ,eb shows the result (babashka auto REPL)" "$(screen)"
  fi
  # Key hints: pressing <space> alone pops up mini.clue's window.
  tmux send-keys -t nvim-clj-e2e Escape ' '
  if wait_screen '+find' 5; then ok "leader key hints are shown"; else not_ok "leader key hints are shown" "$(screen)"; fi
  tmux send-keys -t nvim-clj-e2e Escape ':qa!' Enter
  if wait_screen NVIM_EXITED 15; then ok "quits cleanly"; else not_ok "quits cleanly" "$(screen)"; fi
else
  skip "interactive TUI" "tmux not installed"
fi

echo "# passed $pass, failed $fail"
[ "$fail" -eq 0 ]
