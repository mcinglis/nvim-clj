#!/usr/bin/env bash
# Unit tests for the nvim-clj launcher. No container engine needed: a fake
# `docker`/`podman` on PATH records how it was called.
#
#   test/launcher_test.sh
set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
LAUNCHER="$REPO/nvim-clj"
T=$(mktemp -d "${TMPDIR:-/tmp}/nvim-clj-launcher-test.XXXXXX")
T=$(cd "$T" && pwd -P)
trap 'rm -rf "$T"' EXIT

pass=0
fail=0
n=0
ok() { n=$((n + 1)); pass=$((pass + 1)); echo "ok $n - $1"; }
not_ok() { n=$((n + 1)); fail=$((fail + 1)); echo "not ok $n - $1"; shift; for l in "$@"; do echo "#   $l"; done; }

# --- sandbox: fake HOME, fake engines, a git project ----------------------
export HOME="$T/home"
mkdir -p "$HOME"
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME NVIM_CLJ_IMAGE NVIM_CLJ_ENGINE \
  NVIM_CLJ_NETWORK NVIM_CLJ_PORTS NVIM_CLJ_MOUNT NVIM_CLJ_SHARE_CACHES NVIM_CLJ_USER_DIR \
  NVIM_CLJ_ENV NVIM_CLJ_DOCKER_ARGS SSH_AUTH_SOCK
export TERM=xterm-256color

FAKEBIN="$T/fakebin"
mkdir -p "$FAKEBIN"
# Fake engine: logs argv (one arg per line) and fakes `image inspect`/`pull`/`build`.
for engine in docker podman; do
  cat > "$FAKEBIN/$engine" <<EOF
#!/usr/bin/env bash
log="\${FAKE_ENGINE_LOG:-$T/engine.log}"
{ echo "== $engine"; printf '%s\n' "\$@"; } >> "\$log"
case "\$1 \${2:-}" in
  "image inspect")
    # present (0) or missing (1); with --format, print the inputs label
    if [ "\${FAKE_IMAGE_PRESENT:-0}" = 0 ] && [ "\${3:-}" = --format ]; then echo "\${FAKE_LABEL:-}"; fi
    exit \${FAKE_IMAGE_PRESENT:-0} ;;
  "pull "*) exit \${FAKE_PULL_STATUS:-0} ;;
  "build "*) exit 0 ;;
  "--version "*) echo "\${FAKE_VERSION:-$engine version 0.0.0}"; exit 0 ;;
  "info "*) echo "\${FAKE_INFO:-[\"name=seccomp,profile=builtin\"]}"; exit 0 ;;
esac
exit 0
EOF
  chmod +x "$FAKEBIN/$engine"
done

PROJECT="$T/work/project"
mkdir -p "$PROJECT/src/app" "$T/elsewhere"
git -C "$PROJECT" init -q
echo '(ns app.core)' > "$PROJECT/src/app/core.clj"
echo '(ns notes)' > "$T/elsewhere/notes.clj"

# Run the launcher in a directory with the fake engines first on PATH.
# Output: $OUT (stdout+stderr), status: $STATUS
run() { # dir, args...
  local dir=$1; shift
  OUT=$(cd "$dir" && PATH="$FAKEBIN:$PATH" "$LAUNCHER" "$@" 2>&1)
  STATUS=$?
}
has() { grep -qF -- "$1" <<<"$OUT"; }
expect_has() { # name, needle...
  local name=$1; shift
  local missing=()
  for needle in "$@"; do has "$needle" || missing+=("missing: $needle"); done
  if [ ${#missing[@]} -eq 0 ] && [ "$STATUS" -eq 0 ]; then ok "$name"; else not_ok "$name" "status=$STATUS" "${missing[@]}" "output: $OUT"; fi
}

uid=$(id -u)
gid=$(id -g)

# --- tests --------------------------------------------------------------------
run "$PROJECT/src" --print
expect_has "--print shows a docker run with uid mapping, same-path mount and workdir" \
  "docker run --rm -i" "--user $uid:$gid" "-v $PROJECT:$PROJECT" "-w $PROJECT/src"
expect_has "from a checkout: local image, checkout config mounted live (read-write)" \
  "nvim-clj:local" "-v $REPO/config:/opt/nvim-clj/config "

run "$PROJECT" --print
expect_has "disables SELinux label separation (bind mounts readable on Fedora/Silverblue)" \
  "--security-opt label=disable" "-e HOME=/home/nvim-clj"

if [ "$(uname -s)" = Linux ]; then
  run "$PROJECT" --print
  expect_has "Linux defaults to host networking" "--network host"
fi

run "$PROJECT" --print
if has "/.m2" && [ -d "$HOME/.m2" ] && [ -d "$HOME/.gitlibs" ]; then
  expect_has "shares ~/.m2 and ~/.gitlibs (pre-created as the user)" \
    "-v $HOME/.m2:/home/nvim-clj/.m2" "-v $HOME/.gitlibs:/home/nvim-clj/.gitlibs"
else
  not_ok "shares ~/.m2 and ~/.gitlibs (pre-created as the user)" "$OUT"
fi

expect_has "persists editor state and cache outside the container" \
  "-v $HOME/.local/state/nvim-clj-container:/home/nvim-clj/.local/state" \
  "-v $HOME/.cache/nvim-clj-container:/home/nvim-clj/.cache"

NVIM_CLJ_SHARE_CACHES=0 run "$PROJECT" --print
expect_has "NVIM_CLJ_SHARE_CACHES=0 uses container-private caches" \
  "-v $HOME/.cache/nvim-clj-container/m2:/home/nvim-clj/.m2"

run "$PROJECT/src/app" --print core.clj "$T/elsewhere/notes.clj"
expect_has "mounts directories of files outside the project" "-v $T/elsewhere:$T/elsewhere" "core.clj"
if grep -c -- "-v $PROJECT:$PROJECT" <<<"$OUT" | grep -qx 1; then
  ok "does not mount project files twice"
else
  not_ok "does not mount project files twice" "$OUT"
fi

NVIM_CLJ_NETWORK=bridge NVIM_CLJ_PORTS="7888 9630" run "$PROJECT" --print
expect_has "publishes NVIM_CLJ_PORTS when not on the host network" "--network bridge" "-p 7888:7888" "-p 9630:9630"

HTTPS_PROXY=http://user:s3cret@proxy:3128 run "$PROJECT" --print
if has "-e HTTPS_PROXY" && ! has "s3cret"; then
  ok "passes environment by name, never by value"
else
  not_ok "passes environment by name, never by value" "$OUT"
fi
expect_has "passes TERM" "-e TERM"

mkdir -p "$HOME/.config/nvim-clj-user" "$HOME/.config/clojure-lsp"
touch "$HOME/.gitconfig"
run "$PROJECT" --print
expect_has "mounts user overrides and host config read-only" \
  "-v $HOME/.config/nvim-clj-user:/home/nvim-clj/.config/nvim-clj-user:ro" \
  "NVIM_CLJ_USER_DIR=/home/nvim-clj/.config/nvim-clj-user" \
  "-v $HOME/.gitconfig:/home/nvim-clj/.gitconfig:ro" \
  "-v $HOME/.config/clojure-lsp:/home/nvim-clj/.config/clojure-lsp:ro"

run "$PROJECT" --print --shell -lc 'echo hi'
expect_has "--shell passes through to the entrypoint" "nvim-clj:local --shell -lc"
run "$PROJECT" --print --exec clojure -M:test
expect_has "--exec passes the command" "nvim-clj:local --exec clojure -M:test"
run "$PROJECT" --print --doctor
expect_has "--doctor" "nvim-clj:local --doctor"
run "$PROJECT" --print -- --headless +qa
expect_has "-- passes nvim flags" "nvim-clj:local --headless +qa"

run "$PROJECT" --exec
if [ "$STATUS" -ne 0 ] && has "--exec needs a command"; then ok "--exec without a command fails"; else not_ok "--exec without a command fails" "$OUT"; fi

NVIM_CLJ_ENGINE=podman run "$PROJECT" --print
if [ "$uid" = 0 ]; then
  if has "podman run" && ! has "--userns=keep-id"; then ok "podman as root: no keep-id"; else not_ok "podman as root: no keep-id" "$OUT"; fi
else
  if has "podman run" && has "--userns=keep-id" && ! has "--user "; then ok "podman uses --userns=keep-id"; else not_ok "podman uses --userns=keep-id" "$OUT"; fi
fi

if [ "$uid" != 0 ]; then
  FAKE_VERSION="podman version 5.6.2" run "$PROJECT" --print
  if has "docker run" && has "--userns=keep-id" && ! has "--user "; then
    ok "podman installed as docker (podman-docker) is treated as podman"
  else
    not_ok "podman installed as docker (podman-docker) is treated as podman" "$OUT"
  fi
fi

NVIM_CLJ_IMAGE=example/nvim-clj:dev run "$PROJECT" --print
if [ "$STATUS" -eq 0 ] && has "example/nvim-clj:dev" && ! has "/opt/nvim-clj/config"; then
  ok "NVIM_CLJ_IMAGE selects the image, without the checkout config mount"
else
  not_ok "NVIM_CLJ_IMAGE selects the image, without the checkout config mount" "$OUT"
fi

NVIM_CLJ_DOCKER_ARGS="--memory 4g --cpus 2" run "$PROJECT" --print
expect_has "NVIM_CLJ_DOCKER_ARGS are appended" "--memory 4g --cpus 2"

run / --print
if [ "$STATUS" -ne 0 ] && has "refusing to mount /"; then ok "refuses to mount /"; else not_ok "refuses to mount /" "$OUT"; fi
NVIM_CLJ_MOUNT=/etc run /etc --print
if [ "$STATUS" -ne 0 ] && has "refusing to mount /etc"; then ok "refuses to mount system directories"; else not_ok "refuses to mount system directories" "$OUT"; fi

run "$PROJECT" --print /etc/hosts "$HOME/x.clj"
if [ "$STATUS" -eq 0 ] && ! has "-v /etc:/etc" && ! has "-v $HOME:$HOME" && has "not mounting /etc"; then
  ok "never mounts /etc or \$HOME for files given on the command line"
else
  not_ok "never mounts /etc or \$HOME for files given on the command line" "$OUT"
fi

# Fedora Silverblue: HOME is /home/you, a symlink to /var/home/you.
mkdir -p "$T/var/home/me"
ln -s "$T/var/home" "$T/symhome"
echo '(ns x)' > "$T/var/home/me/x.clj"
OUT=$(cd "$PROJECT" && HOME="$T/symhome/me" PATH="$FAKEBIN:$PATH" "$LAUNCHER" --print "$T/symhome/me/x.clj" 2>&1); STATUS=$?
if [ "$STATUS" -eq 0 ] && ! has "-v $T/var/home/me:$T/var/home/me" && has "not mounting $T/var/home/me"; then
  ok "never mounts \$HOME when it is a symlink (Silverblue /home -> /var/home)"
else
  not_ok "never mounts \$HOME when it is a symlink (Silverblue /home -> /var/home)" "$OUT"
fi

NVIM_CLJ_MOUNT="$PROJECT/src" run "$PROJECT" --print
if [ "$STATUS" -ne 0 ] && has "outside the mount root"; then ok "cwd outside NVIM_CLJ_MOUNT is an error"; else not_ok "cwd outside NVIM_CLJ_MOUNT is an error" "$OUT"; fi

# Real (non --print) invocations against the fake engine.
log_has() { grep -qx -- "$1" "$T/engine.log" 2>/dev/null; }

# Checkout, no image yet: build it (labelled with the inputs hash), never pull.
rm -f "$T/engine.log"
FAKE_IMAGE_PRESENT=1 run "$PROJECT" src/app/core.clj
HASH=$(sed -n 's/^nvim-clj\.inputs=//p' "$T/engine.log" | head -1)
if [ "$STATUS" -eq 0 ] && log_has build && log_has "$REPO" && log_has "nvim-clj:local" \
  && [ ${#HASH} -eq 64 ] && ! log_has pull && log_has src/app/core.clj; then
  ok "checkout: builds nvim-clj:local when missing, then runs it"
else
  not_ok "checkout: builds nvim-clj:local when missing, then runs it" "$(cat "$T/engine.log" 2>/dev/null)" "$OUT"
fi

rm -f "$T/engine.log"
FAKE_LABEL=$HASH run "$PROJECT"
if [ "$STATUS" -eq 0 ] && ! log_has build && log_has run; then
  ok "checkout: no rebuild when the build inputs are unchanged"
else
  not_ok "checkout: no rebuild when the build inputs are unchanged" "$(cat "$T/engine.log")" "$OUT"
fi

rm -f "$T/engine.log"
FAKE_LABEL=0000stale run "$PROJECT"
if [ "$STATUS" -eq 0 ] && log_has build && has "build inputs changed"; then
  ok "checkout: rebuilds when the build inputs changed"
else
  not_ok "checkout: rebuilds when the build inputs changed" "$(cat "$T/engine.log")" "$OUT"
fi

rm -f "$T/engine.log"
NVIM_CLJ_BUILD_ARGS="--build-arg PARSER_SOURCE=git" run "$PROJECT" --build
if [ "$STATUS" -eq 0 ] && log_has build && log_has "PARSER_SOURCE=git" && ! log_has run; then
  ok "--build rebuilds (with NVIM_CLJ_BUILD_ARGS) and exits"
else
  not_ok "--build rebuilds (with NVIM_CLJ_BUILD_ARGS) and exits" "$(cat "$T/engine.log")" "$OUT"
fi

run "$PROJECT" --pull
if [ "$STATUS" -ne 0 ] && has "builds its own image"; then ok "--pull from a checkout explains the local image"; else not_ok "--pull from a checkout explains the local image" "$OUT"; fi

# An explicit image is pulled when missing, and a failed pull is an error.
rm -f "$T/engine.log"
NVIM_CLJ_IMAGE=example/x:1 FAKE_IMAGE_PRESENT=1 run "$PROJECT"
if [ "$STATUS" -eq 0 ] && log_has pull && log_has example/x:1 && ! log_has build; then ok "pulls a missing NVIM_CLJ_IMAGE"; else not_ok "pulls a missing NVIM_CLJ_IMAGE" "$(cat "$T/engine.log" 2>/dev/null)" "$OUT"; fi
NVIM_CLJ_IMAGE=example/x:1 FAKE_IMAGE_PRESENT=1 FAKE_PULL_STATUS=1 run "$PROJECT"
if [ "$STATUS" -ne 0 ] && has "could not pull example/x:1"; then ok "a failed pull is an error"; else not_ok "a failed pull is an error" "$OUT"; fi

rm -f "$T/engine.log"
FAKE_INFO='["name=rootless"]' run "$PROJECT"
if grep -q '^run$' "$T/engine.log" && ! grep -q '^--user$' "$T/engine.log"; then
  ok "rootless docker: no --user mapping"
else
  not_ok "rootless docker: no --user mapping" "$(cat "$T/engine.log")"
fi

# No engine at all: point PATH at a directory with just the basics.
NOENGINE="$T/noengine"
mkdir -p "$NOENGINE"
for t in bash env uname id git dirname basename readlink sed cat mkdir pwd grep; do
  p=$(command -v "$t") && ln -sf "$p" "$NOENGINE/$t"
done
OUT=$(cd "$PROJECT" && PATH="$NOENGINE" "$LAUNCHER" 2>&1)
STATUS=$?
if [ "$STATUS" -ne 0 ] && has "nvim-clj --local"; then ok "without docker/podman suggests --local"; else not_ok "without docker/podman suggests --local" "$OUT"; fi

run "$PROJECT" --install "$T/bin"
if [ "$STATUS" -eq 0 ] && [ -L "$T/bin/nvim-clj" ] && [ "$(readlink "$T/bin/nvim-clj")" = "$LAUNCHER" ]; then
  ok "--install from a checkout symlinks the checkout's launcher"
else
  not_ok "--install from a checkout symlinks the checkout's launcher" "$OUT" "$(ls -l "$T/bin" 2>&1)"
fi
OUT=$(cd "$PROJECT" && PATH="$FAKEBIN:$PATH" "$T/bin/nvim-clj" --print 2>&1); STATUS=$?
expect_has "the symlinked command runs the checkout (local image, live config)" "nvim-clj:local" "-v $REPO/config:/opt/nvim-clj/config"

# A plain copy (not in a checkout) uses the published image.
mkdir -p "$T/copy"
cp "$LAUNCHER" "$T/copy/nvim-clj"
OUT=$(cd "$PROJECT" && PATH="$FAKEBIN:$PATH" "$T/copy/nvim-clj" --print 2>&1); STATUS=$?
if [ "$STATUS" -eq 0 ] && has "ghcr.io/mcinglis/nvim-clj:latest" && ! has "/opt/nvim-clj/config"; then
  ok "a copy outside a checkout uses ghcr.io/mcinglis/nvim-clj:latest"
else
  not_ok "a copy outside a checkout uses ghcr.io/mcinglis/nvim-clj:latest" "$OUT"
fi
OUT=$(cd "$PROJECT" && PATH="$FAKEBIN:$PATH" "$T/copy/nvim-clj" --build 2>&1); STATUS=$?
if [ "$STATUS" -ne 0 ] && has "must be run from a checkout"; then ok "--build outside a checkout explains why it cannot"; else not_ok "--build outside a checkout explains why it cannot" "$OUT"; fi
OUT=$(cd "$PROJECT" && PATH="$FAKEBIN:$PATH" "$T/copy/nvim-clj" --install "$T/bin2" 2>&1); STATUS=$?
if [ "$STATUS" -eq 0 ] && [ ! -L "$T/bin2/nvim-clj" ] && cmp -s "$LAUNCHER" "$T/bin2/nvim-clj"; then
  ok "--install from a copy copies it"
else
  not_ok "--install from a copy copies it" "$OUT"
fi

# Piped execution (bash -c "$(curl ...)"): no script file on disk.
OUT=$(cd "$PROJECT" && PATH="$FAKEBIN:$PATH" bash -c "$(cat "$LAUNCHER")" nvim-clj --print 2>&1); STATUS=$?
expect_has "works when run as bash -c \"\$(curl ...)\"" "docker run --rm -i" "-v $PROJECT:$PROJECT" "ghcr.io/mcinglis/nvim-clj:latest"

run "$PROJECT" --local --print
if [ "$STATUS" -ne 0 ] && has "--print does not apply to --local"; then ok "--local is a modifier, not a mode (--local --print)"; else not_ok "--local is a modifier, not a mode (--local --print)" "$OUT"; fi

run "$PROJECT" --help
expect_has "--help prints usage" "Usage: nvim-clj" "NVIM_CLJ_IMAGE"

echo "# passed $pass, failed $fail"
[ "$fail" -eq 0 ]
