#!/usr/bin/env bash
# Install the nvim-clj toolchain into a prefix, verifying every download
# against the SHA-256 sums pinned in versions.env.
#
#   scripts/install-tools.sh --prefix DIR [--only "a b"] [--skip "a b"] [--force]
#   scripts/install-tools.sh --print-checksums
#       after bumping versions in versions.env: download every asset for every
#       platform and print the SHA256_* lines to paste back into versions.env
#
# Components: nvim clojure clojure-lsp bb clj-kondo tree-sitter lein
# Result: DIR/bin/{nvim,clojure,clj,clojure-lsp,bb,clj-kondo,tree-sitter,lein}
# Requires: bash, curl, tar, gzip, unzip, sha256sum|shasum. Java is NOT
# installed here (the image uses the distro JDK; locally bring your own).
# Works on Linux and macOS (x86_64, arm64); bash 3.2 compatible.
set -euo pipefail

ALL_COMPONENTS="nvim clojure clojure-lsp bb clj-kondo tree-sitter lein"

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

PREFIX=""
ONLY=""
SKIP=""
FORCE=0
VERSIONS_FILE=""
PRINT_CHECKSUMS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) PREFIX="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --skip) SKIP="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --versions) VERSIONS_FILE="$2"; shift 2 ;;
    --print-checksums) PRINT_CHECKSUMS=1; shift ;;
    -h|--help) usage 0 ;;
    *) echo "install-tools: unknown argument: $1" >&2; usage 2 ;;
  esac
done
[ -n "$PREFIX" ] || [ "$PRINT_CHECKSUMS" = 1 ] || { echo "install-tools: --prefix is required" >&2; usage 2; }

script_dir=$(cd "$(dirname "$0")" && pwd)
if [ -z "$VERSIONS_FILE" ]; then
  for f in "$script_dir/../versions.env" "$script_dir/versions.env"; do
    if [ -f "$f" ]; then VERSIONS_FILE=$f; break; fi
  done
fi
[ -f "$VERSIONS_FILE" ] || { echo "install-tools: versions.env not found" >&2; exit 1; }
# shellcheck disable=SC1090,SC1091
. "$VERSIONS_FILE"

log() { printf '[install-tools] %s\n' "$*" >&2; }
die() { printf '[install-tools] ERROR: %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
  Linux) OS=linux ;;
  Darwin) OS=darwin ;;
  *) die "unsupported OS: $(uname -s)" ;;
esac
case "$(uname -m)" in
  x86_64|amd64) ARCH=x86_64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac

if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
  die "need sha256sum or shasum"
fi
for t in curl tar gzip unzip; do
  command -v "$t" >/dev/null 2>&1 || die "missing required command: $t"
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/nvim-clj-tools.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

gh_release() { printf 'https://github.com/%s/releases/download/%s/%s' "$1" "$2" "$3"; }

# asset_url COMPONENT OS ARCH -> download URL. The single place that knows
# each project's release asset naming.
asset_url() {
  local c=$1 os=$2 arch=$3 a=""
  case "$c" in
    nvim)
      case "$os-$arch" in
        linux-x86_64) a=nvim-linux-x86_64.tar.gz ;;
        linux-arm64) a=nvim-linux-arm64.tar.gz ;;
        darwin-x86_64) a=nvim-macos-x86_64.tar.gz ;;
        darwin-arm64) a=nvim-macos-arm64.tar.gz ;;
      esac
      gh_release neovim/neovim "v$NVIM_VERSION" "$a" ;;
    clojure-lsp)
      case "$os-$arch" in
        linux-x86_64) a=clojure-lsp-native-static-linux-amd64.zip ;;
        linux-arm64) a=clojure-lsp-native-linux-aarch64.zip ;;
        darwin-x86_64) a=clojure-lsp-native-macos-amd64.zip ;;
        darwin-arm64) a=clojure-lsp-native-macos-aarch64.zip ;;
      esac
      gh_release clojure-lsp/clojure-lsp "$CLOJURE_LSP_VERSION" "$a" ;;
    clj-kondo)
      case "$os-$arch" in
        linux-x86_64) a=linux-static-amd64 ;;
        linux-arm64) a=linux-aarch64 ;;
        darwin-x86_64) a=macos-amd64 ;;
        darwin-arm64) a=macos-aarch64 ;;
      esac
      gh_release clj-kondo/clj-kondo "v$CLJ_KONDO_VERSION" "clj-kondo-$CLJ_KONDO_VERSION-$a.zip" ;;
    bb)
      case "$os-$arch" in
        linux-x86_64) a=linux-amd64-static ;;
        linux-arm64) a=linux-aarch64-static ;;
        darwin-x86_64) a=macos-amd64 ;;
        darwin-arm64) a=macos-aarch64 ;;
      esac
      gh_release babashka/babashka "v$BABASHKA_VERSION" "babashka-$BABASHKA_VERSION-$a.tar.gz" ;;
    tree-sitter)
      case "$os-$arch" in
        linux-x86_64) a=tree-sitter-linux-x64.gz ;;
        linux-arm64) a=tree-sitter-linux-arm64.gz ;;
        darwin-x86_64) a=tree-sitter-macos-x64.gz ;;
        darwin-arm64) a=tree-sitter-macos-arm64.gz ;;
      esac
      gh_release tree-sitter/tree-sitter "v$TREE_SITTER_VERSION" "$a" ;;
    clojure)
      gh_release clojure/brew-install "$CLOJURE_CLI_VERSION" "clojure-tools-$CLOJURE_CLI_VERSION.tar.gz" ;;
    lein)
      printf 'https://raw.githubusercontent.com/technomancy/leiningen/%s/bin/lein' "$LEIN_SCRIPT_COMMIT" ;;
    lein-jar)
      gh_release technomancy/leiningen "$LEIN_VERSION" "leiningen-$LEIN_VERSION-standalone.jar" ;;
    *) die "unknown asset: $c" ;;
  esac
}

# Name of the checksum variable (without SHA256_) for COMPONENT OS ARCH.
sum_key() {
  local key
  key=$(printf '%s' "$1" | tr '-' '_')
  case "$1" in
    clojure|lein|lein-jar) printf '%s_any_any' "$key" ;;
    *) printf '%s_%s_%s' "$key" "$2" "$3" ;;
  esac
}

# fetch COMPONENT -> prints the path of the verified download
fetch() {
  local key url out var expected actual
  key=$(sum_key "$1" "$OS" "$ARCH")
  url=$(asset_url "$1" "$OS" "$ARCH")
  out="$TMP/$(basename "$url")"
  var="SHA256_${key}"
  expected="${!var:-}"
  log "downloading $url"
  curl -fsSL --retry 4 --retry-delay 2 --connect-timeout 20 -o "$out" "$url" || die "download failed: $url"
  if [ -z "$expected" ]; then
    if [ "${NVIM_CLJ_ALLOW_UNVERIFIED:-0}" = 1 ]; then
      log "WARNING: no checksum pinned for $key; continuing (NVIM_CLJ_ALLOW_UNVERIFIED=1)"
    else
      die "no checksum pinned for $key (set NVIM_CLJ_ALLOW_UNVERIFIED=1 to override)"
    fi
  else
    actual=$(sha256 "$out")
    [ "$actual" = "$expected" ] || die "checksum mismatch for $(basename "$url"): expected $expected, got $actual"
  fi
  printf '%s\n' "$out"
}

install_nvim() {
  local f
  f=$(fetch nvim)
  rm -rf "$PREFIX/lib/nvim"
  mkdir -p "$PREFIX/lib/nvim"
  tar -xzf "$f" -C "$PREFIX/lib/nvim" --strip-components=1
  ln -sfn ../lib/nvim/bin/nvim "$PREFIX/bin/nvim"
}

install_zip_binary() { # component (zip contains a binary of the same name)
  local f
  f=$(fetch "$1")
  rm -rf "$TMP/unzip" && mkdir -p "$TMP/unzip"
  unzip -q -o "$f" -d "$TMP/unzip"
  install -m 0755 "$TMP/unzip/$1" "$PREFIX/bin/$1"
}

install_bb() {
  local f
  f=$(fetch bb)
  rm -rf "$TMP/bb" && mkdir -p "$TMP/bb"
  tar -xzf "$f" -C "$TMP/bb"
  install -m 0755 "$TMP/bb/bb" "$PREFIX/bin/bb"
}

install_tree_sitter() {
  local f
  f=$(fetch tree-sitter)
  gzip -dc "$f" > "$TMP/tree-sitter"
  install -m 0755 "$TMP/tree-sitter" "$PREFIX/bin/tree-sitter"
}

# Same steps as the official linux-install.sh / posix-install.sh, but into PREFIX.
install_clojure() {
  local v=$CLOJURE_CLI_VERSION f src lib
  f=$(fetch clojure)
  rm -rf "$TMP/ct" && mkdir -p "$TMP/ct"
  tar -xzf "$f" -C "$TMP/ct"
  src="$TMP/ct/clojure-tools"
  lib="$PREFIX/lib/clojure"
  rm -rf "$lib" && mkdir -p "$lib/libexec" "$PREFIX/share/man/man1"
  install -m 0644 "$src/deps.edn" "$src/example-deps.edn" "$src/tools.edn" "$lib/"
  install -m 0644 "$src/exec.jar" "$src/clojure-tools-$v.jar" "$lib/libexec/"
  sed -e "s@PREFIX@$lib@g" "$src/clojure" > "$TMP/clojure"
  sed -e "s@BINDIR@$PREFIX/bin@g" "$src/clj" > "$TMP/clj"
  install -m 0755 "$TMP/clojure" "$TMP/clj" "$PREFIX/bin/"
  install -m 0644 "$src/clojure.1" "$src/clj.1" "$PREFIX/share/man/man1/"
}

install_lein() {
  local script jar dir="$PREFIX/lib/lein"
  script=$(fetch lein)
  jar=$(fetch lein-jar)
  mkdir -p "$dir"
  install -m 0755 "$script" "$dir/lein"
  install -m 0644 "$jar" "$dir/leiningen-$LEIN_VERSION-standalone.jar"
  {
    echo '#!/bin/sh'
    echo '# nvim-clj wrapper: use the pre-downloaded Leiningen jar (no self-install).'
    # shellcheck disable=SC2016
    printf ': "${LEIN_JAR:=%s}"\n' "$dir/leiningen-$LEIN_VERSION-standalone.jar"
    echo 'export LEIN_JAR'
    # shellcheck disable=SC2016
    printf 'exec "%s" "$@"\n' "$dir/lein"
  } > "$PREFIX/bin/lein"
  chmod 0755 "$PREFIX/bin/lein"
}

print_checksums() {
  local c os arch url f
  for c in nvim clojure-lsp bb clj-kondo tree-sitter; do
    for os in linux darwin; do
      for arch in x86_64 arm64; do
        url=$(asset_url "$c" "$os" "$arch")
        f="$TMP/$(basename "$url")"
        curl -fsSL --retry 4 -o "$f" "$url" || die "download failed: $url"
        printf 'SHA256_%s=%s\n' "$(sum_key "$c" "$os" "$arch")" "$(sha256 "$f")"
        rm -f "$f"
      done
    done
  done
  for c in clojure lein lein-jar; do
    url=$(asset_url "$c" any any)
    f="$TMP/$(basename "$url")"
    curl -fsSL --retry 4 -o "$f" "$url" || die "download failed: $url"
    printf 'SHA256_%s=%s\n' "$(sum_key "$c" any any)" "$(sha256 "$f")"
    rm -f "$f"
  done
}

version_of() {
  case "$1" in
    nvim) echo "$NVIM_VERSION" ;;
    clojure) echo "$CLOJURE_CLI_VERSION" ;;
    clojure-lsp) echo "$CLOJURE_LSP_VERSION" ;;
    bb) echo "$BABASHKA_VERSION" ;;
    clj-kondo) echo "$CLJ_KONDO_VERSION" ;;
    tree-sitter) echo "$TREE_SITTER_VERSION" ;;
    lein) echo "$LEIN_VERSION" ;;
    *) die "unknown component: $1" ;;
  esac
}

contains() { case " $1 " in *" $2 "*) return 0 ;; *) return 1 ;; esac; }

if [ "$PRINT_CHECKSUMS" = 1 ]; then
  print_checksums
  exit 0
fi

mkdir -p "$PREFIX/bin" "$PREFIX/lib" "$PREFIX/.installed"
PREFIX=$(cd "$PREFIX" && pwd)

components=${ONLY:-$ALL_COMPONENTS}
for c in $components; do
  contains "$ALL_COMPONENTS" "$c" || die "unknown component: $c (known: $ALL_COMPONENTS)"
  if [ -n "$SKIP" ] && contains "$SKIP" "$c"; then
    continue
  fi
  v=$(version_of "$c")
  marker="$PREFIX/.installed/$c-$v"
  if [ -f "$marker" ] && [ "$FORCE" != 1 ]; then
    log "$c $v already installed"
    continue
  fi
  log "installing $c $v ($OS/$ARCH)"
  case "$c" in
    nvim) install_nvim ;;
    clojure) install_clojure ;;
    clojure-lsp) install_zip_binary clojure-lsp ;;
    bb) install_bb ;;
    clj-kondo) install_zip_binary clj-kondo ;;
    tree-sitter) install_tree_sitter ;;
    lein) install_lein ;;
  esac
  rm -f "$PREFIX/.installed/$c-"*
  touch "$marker"
done
log "done: $PREFIX/bin"
