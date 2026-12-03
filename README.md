# nvim-clj

A containerized Neovim distribution for Clojure: a REPL-connected,
LSP-powered, structurally-editing Clojure editor, with nothing installed on
your machine except Docker or Podman.

```sh
git clone https://github.com/mcinglis/nvim-clj ~/src/nvim-clj
~/src/nvim-clj/nvim-clj --install   # symlinks ~/.local/bin/nvim-clj -> the checkout
cd ~/my-project && nvim-clj src/my/app.clj
```

The first run builds the image from the checkout, which takes a few minutes.
After that it starts in about a second. See [Working on nvim-clj](#working-on-nvim-clj).

## What you get

| | |
|---|---|
| Editor | Neovim 0.12.7. Plugins via the built-in `vim.pack`, pinned by `nvim-pack-lock.json` |
| REPL | [Conjure](https://github.com/Olical/conjure) v4.60.0, `:CljJackIn` (nREPL 1.8.0 + cider-nrepl 0.64.1), zero-setup babashka REPL |
| LSP | [clojure-lsp](https://clojure-lsp.io) 2026.10.15 with clj-kondo diagnostics, cljfmt formatting and `:CljLsp` refactorings |
| Structural editing | [nvim-paredit](https://github.com/julienvincent/nvim-paredit) v1.2.0 (tree-sitter based) |
| Syntax | tree-sitter: clojure, java, javascript, json, yaml, toml, html, css, sql, bash, dockerfile, regex |
| UI | [mini.nvim](https://github.com/nvim-mini/mini.nvim) v0.18.0: picker, file explorer, key hints, statusline, git, diff signs |
| Toolchain | OpenJDK 21, Clojure CLI 1.12.7.1681, Leiningen 2.13.1, babashka 1.13.230, clj-kondo 2026.12.01, ripgrep, git |

Every downloaded binary is pinned with a SHA-256 in `versions.env`, and every
plugin is pinned to a tag or commit.

## Ways to run it

| How | Image | Needs |
|---|---|---|
| `nvim-clj`, symlinked to a checkout (`--install`), or `./nvim-clj` in it | `nvim-clj:local`, built from the checkout and rebuilt when needed; the checkout's `config/` is used live | Docker or Podman |
| `bash -c "$(curl -fsSL https://raw.githubusercontent.com/mcinglis/nvim-clj/main/nvim-clj)" nvim-clj`, or a copy of the script | `ghcr.io/mcinglis/nvim-clj:latest`, pulled (CI publishes it from `main`) | Docker or Podman |
| `docker run --rm -it -v "$PWD:$PWD" -w "$PWD" ghcr.io/mcinglis/nvim-clj` | as above, without the launcher's uid mapping, caches and config | Docker |
| `nvim-clj --local` | none: uses `NVIM_APPNAME=nvim-clj` and the checkout's `config/`; the first run installs missing tools (Neovim included) into `~/.local/share/nvim-clj/tools` and bootstraps plugins in about 15 s | git, curl; Java for JVM REPLs |

`NVIM_CLJ_IMAGE` overrides the choice. For example,
`NVIM_CLJ_IMAGE=ghcr.io/mcinglis/nvim-clj nvim-clj` runs the published image
from a checkout.

What the launcher does for you:

* **Same-path mounts.** It mounts the project (git root, or the current
  directory) at the same absolute path inside the container. File paths in
  diagnostics, stack traces and `.nrepl-port` therefore mean the same thing
  inside and outside the container. Files you name on the command line that
  live elsewhere get their directory mounted too. It never mounts system
  directories or your whole home.
* **Your uid.** It runs as your uid/gid (`--userns=keep-id` on Podman, nothing
  on rootless Docker), so files the editor or the REPL creates belong to you.
* **SELinux (Fedora, Silverblue, RHEL).** It runs the container with
  `--security-opt label=disable`, as toolbox and distrobox do. That way
  mounted files stay readable and writable without relabelling your project,
  caches or config with `:z`. Podman installed as `docker` (`podman-docker`)
  is detected and treated as Podman.
* **Shared Clojure caches.** `~/.m2`, `~/.gitlibs`, `~/.lein`, `~/.deps.clj`
  and `~/.clojure` are shared with the host, so dependencies are downloaded once.
  Set `NVIM_CLJ_SHARE_CACHES=0` to keep separate ones.
* **Persistent editor state.** Undo history, shada and LSP caches live in
  `~/.local/state/nvim-clj-container` and `~/.cache/nvim-clj-container`.
* **Your configuration, read-only.** `~/.gitconfig`, `~/.config/clojure-lsp`,
  `~/.config/clj-kondo` and your SSH agent are mounted read-only.
* **Host networking (Linux).** Conjure can connect to a REPL you started on the
  host, and host tools can connect to a REPL started in the editor, both through
  `.nrepl-port`. On macOS, set `NVIM_CLJ_NETWORK=host` (Docker Desktop 4.34+),
  or publish ports with `NVIM_CLJ_PORTS="7888"`.
* **Offline start.** Nothing is downloaded at startup: the image starts with
  `--network none`.

Other launcher commands: `--shell`, `--exec CMD…` (e.g. `--exec clojure -M:test`),
`--doctor`, `--version`, `--build` (rebuild the local image now), `--pull`
(published image only), `--print` (show the `docker run` command). `--local` combines with `--doctor`, `--version`, `--shell`
and `--exec`. Run `nvim-clj --help` for the environment variables.

## Using it

`<leader>` is <kbd>Space</kbd> and `<localleader>` is <kbd>,</kbd>. Press either one
and wait a moment to see the available keys.

**REPL**

* Open any `.clj` or `.bb` file outside a JVM project and evaluate with `,ee`.
  Conjure starts a babashka nREPL for you, with no setup.
* In a `deps.edn`, `project.clj` or `shadow-cljs.edn` project, run `:CljJackIn`
  (`<Space>rj`). It starts an nREPL with cider-nrepl in a split and connects
  Conjure to it. You can pass aliases, profiles or a build:
  `:CljJackIn deps :dev:test`, `:CljJackIn lein +dev`, `:CljJackIn shadow app`.
  Stop it with `:CljJackOut` (`<Space>rq`).
* If you already have a REPL running, Conjure connects through `.nrepl-port`
  (`,cf` reconnects).
* Common Conjure keys: `,ee` form, `,er` root form, `,eb` buffer, `,e!` replace
  the form with its result, `,ls` log, `,tn` run the namespace's tests, `,K`
  REPL docs, `,gd` REPL go-to-definition. `:ConjureSchool` (`<Space>rs`) is an
  interactive tutorial.

**LSP** (clojure-lsp): `K` hover, `gd` definition, `grr` references, `grn`
rename, `gra` code actions, `<Space>cf` format, `<Space>cn` clean ns,
`<Space>cm` add missing require, `<Space>ce` extract function, and
`:CljLsp <refactoring>` (tab-completes) for everything else.

**Paredit:** `>)` / `<)` slurp/barf forwards, `<(` / `>(` slurp/barf backwards,
`>e` / `<e` drag element, `>f` / `<f` drag form, `,o` raise form, `,@` splice,
`af` / `if` form text objects, `W` / `B` / `E` element motions.

**Finding things:** `<Space><Space>` files, `<Space>fg` live grep, `<Space>fb`
buffers, `<Space>fd` diagnostics, `<Space>fs` symbols, `<Space>e` file explorer,
`<Space>g…` git.

The clipboard copies through the terminal (OSC 52), which works over SSH and in
tmux with `set -g set-clipboard on`.

## Customizing

Put overrides in `~/.config/nvim-clj-user/` (or `$NVIM_CLJ_USER_DIR`). The
launcher mounts this directory read-only into the container, and `--local`
reads it in place.

```
~/.config/nvim-clj-user/
  pre.lua                  -- before plugins load: vim.g.nvim_clj_* options
  init.lua                 -- last: your keymaps, options, autocommands
  after/ftplugin/clojure.lua
  pack/extra/start/<plugin>/   -- extra plugins: git clone them here
```

Options for `pre.lua`:

```lua
vim.g.nvim_clj_colorscheme = 'habamax'      -- or env NVIM_CLJ_COLORSCHEME
vim.g.nvim_clj_nerd_font = true             -- icons (env NVIM_CLJ_NERD_FONT=1)
vim.g.nvim_clj_jackin_aliases = ':dev:test' -- default aliases for :CljJackIn
vim.g.nvim_clj_lsp_autocomplete = false     -- no completion popup while typing
vim.g.nvim_clj_paredit = false
vim.g.nvim_clj_conjure_sponsor_line = true -- keep Conjure's "Sponsored by" log line
vim.g['conjure#mapping#doc_word'] = { 'K' } -- any Conjure option
```

To change what goes into the image, pass build args through
`NVIM_CLJ_BUILD_ARGS` (or edit the Dockerfile in your checkout):
`--build-arg EXTRA_APT_PACKAGES="nodejs npm"` adds shadow-cljs support,
`--build-arg JDK_PACKAGE=openjdk-25-jdk-headless` swaps the JDK, and
`--build-arg PARSER_SOURCE=git` is for proxies that block GitHub archive
downloads. For a TLS-intercepting proxy, drop its CA into `docker/certs/*.crt`
(git-ignored).

## Design notes: lessons from other distributions

| Technique | Where it comes from | How nvim-clj uses it |
|---|---|---|
| Self-bootstrapping `init.lua` (clone the plugin manager or plugins on first start) | lazy.nvim-based starters: kickstart.nvim, LazyVim starter | `vim.pack.add(…, { confirm = false })`. Neovim 0.12 ships the plugin manager, so there is no manager to clone. |
| Lockfile in the config repository | `lazy-lock.json` | `nvim-pack-lock.json` is committed, so fresh installs get the exact revisions that were tested. |
| Isolated side-by-side configs | `NVIM_APPNAME` ("try LazyVim without replacing your config") | `--local` runs with `NVIM_APPNAME=nvim-clj` and links the config to `~/.config/nvim-clj`. |
| Try-before-install script | Conjure's `curl -fL conjure.oli.me.uk/school \| sh` | `bash -c "$(curl …/nvim-clj)"` runs the launcher without saving it. |
| Docker images of distributions | community LazyVim/AstroNvim images that run a headless sync in the Dockerfile | Plugins and tree-sitter parsers are installed at build time by `nvim --headless "+lua require('nvim_clj.bake').main()"`. The image never downloads at startup, and the build fails if the editor reports any startup error. |
| Health check | `:checkhealth`, `:LazyHealth` | `:checkhealth nvim_clj` and `nvim-clj --doctor`. |
| Running as the host user with same-path mounts | devcontainers, toolbox/distrobox | Implemented in the launcher, with a passwd entry added at runtime so ssh and git work for any uid. |

Other decisions:

* **No nvim-lspconfig, no completion plugin.** Neovim 0.11+ has `vim.lsp.config`
  and `vim.lsp.enable`, and 0.12 has LSP auto-completion built in. That leaves
  four plugin repositories in total.
* **Plugins must not have git submodules.** `vim.pack` clones submodules
  recursively. rainbow-delimiters.nvim was dropped because it pulls test-only
  submodules from a second git host on every install.
* **A babashka REPL only where it helps.** Conjure's auto-REPL is ideal for
  scratch files and bb scripts, but misleading in a JVM project. There it is
  disabled per buffer, and a notice points to `:CljJackIn`.
* **Conjure fix.** Conjure v4.60.0 passes a command name where `termopen()`
  expects a function, so a crashed or stopped auto-REPL raised `E117` and was
  never cleaned up: Conjure kept a stale `.nrepl-port` and never started a new
  REPL. `clojure.lua` defines the missing function (tested in both directions).

## Working on nvim-clj

Run it from your checkout (`nvim-clj --install` once, or `make install`). How
each kind of change reaches the editor:

| You change | Takes effect | Why |
|---|---|---|
| Neovim config (`config/**/*.lua`, `config/lsp/`) | next start of `nvim-clj` | the checkout's `config/` is mounted over the image's, read-write |
| the plugin list (`config/lua/nvim_clj/plugins.lua`) | next start: the image is rebuilt with the plugin installed, and `vim.pack` records it in your `config/nvim-pack-lock.json`, ready to commit | plugins are baked into the image |
| `Dockerfile`, `versions.env`, `scripts/install-tools.sh`, `docker/`, parser list, `bake.lua` | next start: the image is rebuilt | `nvim-clj` hashes these files and compares the hash to a label on `nvim-clj:local` |
| the launcher (`nvim-clj`) | immediately | `~/.local/bin/nvim-clj` is a symlink to it |

`./nvim-clj --build` forces a rebuild, and `--print` shows the exact
`docker run` command. Rebuilds reuse Docker's layer cache, so changing the
plugin list costs about a minute, not a full build.

Tests:

```sh
make lint            # shellcheck
make test-launcher   # 41 launcher tests against a fake docker/podman
make test-install    # checksum enforcement of the installer
make test-image      # 25-test integration suite in nvim-clj:local, with your config/
make e2e             # real container: uid mapping, persisted state, offline start,
                     # external REPL, the checkout workflow above, tmux-driven TUI
make test-local      # --local from an empty $HOME, then the integration suite
make checksums       # after bumping a version in versions.env
```

The integration suite (`test/nvim/run.lua`) runs inside the fully loaded
editor. It covers startup errors, the lockfile, filetypes, tree-sitter,
paredit edits, clojure-lsp (attach, diagnostics, go-to-definition, formatting,
clean-ns), Conjure evaluation against the babashka auto-REPL, `:CljJackIn` end
to end, the Conjure fix, user overrides and the health report. The JVM
jack-in test downloads from Maven Central, so it only runs with
`NVIM_CLJ_TEST_JVM=1`, which CI sets. CI (`.github/workflows/ci.yml`) runs
everything and publishes `ghcr.io/mcinglis/nvim-clj:latest` from `main`.
