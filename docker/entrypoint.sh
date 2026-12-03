#!/bin/sh
# nvim-clj container entrypoint.
#
#   (no args) / FILE...   nvim [args]
#   --shell [ARGS]        bash
#   --exec CMD [ARGS]     run CMD (e.g. --exec clojure -M:test)
#   --doctor              print :checkhealth nvim_clj and exit non-zero on errors
#   --version             print tool versions
set -eu

# The launcher runs us as the host user's uid, which has no passwd entry in
# the image. Some tools (ssh, git over ssh, whoami) need one.
uid=$(id -u)
gid=$(id -g)
if ! getent passwd "$uid" >/dev/null 2>&1 && [ -w /etc/passwd ]; then
  echo "${NVIM_CLJ_USER:-nvim-clj}:x:${uid}:${gid}:nvim-clj:${HOME}:/bin/bash" >> /etc/passwd
fi
if ! getent group "$gid" >/dev/null 2>&1 && [ -w /etc/group ]; then
  echo "nvim-clj:x:${gid}:" >> /etc/group
fi
mkdir -p "$HOME/.local/state" "$HOME/.cache" 2>/dev/null || true

case "${1:-}" in
  --shell)
    shift
    exec bash "$@"
    ;;
  --exec)
    shift
    [ $# -gt 0 ] || { echo "nvim-clj: --exec needs a command" >&2; exit 2; }
    exec "$@"
    ;;
  --doctor)
    report=$(mktemp)
    nvim --headless \
      -c 'checkhealth nvim_clj' \
      -c "lua vim.fn.writefile(vim.api.nvim_buf_get_lines(0, 0, -1, false), '$report')" \
      -c 'qall!' >/dev/null 2>&1 || true
    cat "$report"
    if grep -q 'ERROR' "$report"; then exit 1; fi
    exit 0
    ;;
  --version)
    echo "nvim-clj (image revision: ${NVIM_CLJ_REVISION:-local})"
    nvim --version | head -1
    clojure --version 2>/dev/null | tail -1
    clojure-lsp --version 2>/dev/null | head -1
    bb --version
    clj-kondo --version
    LEIN_SILENT=1 lein version 2>/dev/null | grep -v '^Picked up' || true
    java -version 2>&1 | grep -v '^Picked up' | head -1
    exit 0
    ;;
esac

exec nvim "$@"
