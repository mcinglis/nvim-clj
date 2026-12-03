# nvim-clj: Neovim + Clojure toolchain, fully pre-installed so the editor
# starts offline with no first-run downloads.
#
#   docker build -t nvim-clj .          (Docker 23+ / BuildKit, or Podman 4+)
#   docker run --rm -it -v "$PWD:$PWD" -w "$PWD" nvim-clj
#
# Build args:
#   BASE_IMAGE          Ubuntu-based image to start from (default ubuntu:24.04)
#   JDK_PACKAGE         apt package for Java (default openjdk-21-jdk-headless)
#   EXTRA_APT_PACKAGES  extra apt packages, e.g. "nodejs npm" for shadow-cljs
#   PARSER_SOURCE       "tarball" (default) or "git" for proxies that block
#                       GitHub archive downloads but allow git
# Extra CA certificates (corporate proxies): put *.crt files in docker/certs/.

ARG BASE_IMAGE=ubuntu:24.04

############################################################################
FROM ${BASE_IMAGE} AS base
ARG DEBIAN_FRONTEND=noninteractive
ARG JDK_PACKAGE=openjdk-21-jdk-headless
ARG EXTRA_APT_PACKAGES=""

# Certificates first, so the JDK's trust store picks them up when installed.
COPY docker/certs/ /usr/local/share/ca-certificates/nvim-clj/
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates curl git openssh-client less ripgrep unzip gzip tar xz-utils \
      locales tini rlwrap tzdata ${JDK_PACKAGE} ${EXTRA_APT_PACKAGES}; \
    update-ca-certificates; \
    sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen; \
    rm -rf /var/lib/apt/lists/*

ENV LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    NVIM_APPNAME=nvim-clj \
    NVIM_CLJ_CONTAINER=1 \
    HOME=/home/nvim-clj \
    PATH=/opt/nvim-clj/tools/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Home for whatever uid the launcher runs as (`--user $(id -u):$(id -g)`).
# Config and data are symlinks into /opt so they stay part of the image while
# state (~/.local/state) and caches (~/.cache, ~/.m2 ...) are mounted volumes.
RUN set -eux; \
    mkdir -p /opt/nvim-clj/config /opt/nvim-clj/share \
             "$HOME/.config" "$HOME/.local/share" "$HOME/.local/state" "$HOME/.cache"; \
    ln -s /opt/nvim-clj/config "$HOME/.config/nvim-clj"; \
    ln -s /opt/nvim-clj/share "$HOME/.local/share/nvim-clj"; \
    chmod -R a+rwX "$HOME"; \
    chmod a+w /etc/passwd /etc/group

############################################################################
FROM base AS tools
COPY versions.env /tmp/nvim-clj/versions.env
COPY scripts/install-tools.sh /tmp/nvim-clj/install-tools.sh
RUN /tmp/nvim-clj/install-tools.sh --prefix /opt/nvim-clj/tools --versions /tmp/nvim-clj/versions.env \
 && rm -rf /tmp/nvim-clj

############################################################################
# Install plugins (from nvim-pack-lock.json) and compile tree-sitter parsers.
FROM tools AS bake
ARG DEBIAN_FRONTEND=noninteractive
ARG PARSER_SOURCE=tarball
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev && rm -rf /var/lib/apt/lists/*
COPY config/ /opt/nvim-clj/config/
RUN NVIM_CLJ_PARSER_SOURCE=${PARSER_SOURCE} \
    nvim --headless "+lua require('nvim_clj.bake').main()" \
 && rm -rf "$HOME/.cache/nvim-clj" "$HOME/.local/state/nvim-clj"

############################################################################
FROM base AS final
ARG NVIM_CLJ_REVISION=local
LABEL org.opencontainers.image.title="nvim-clj" \
      org.opencontainers.image.description="Neovim distribution for Clojure: Conjure, clojure-lsp, paredit, babashka, Clojure CLI, Leiningen" \
      org.opencontainers.image.revision="${NVIM_CLJ_REVISION}"

COPY --from=tools /opt/nvim-clj/tools /opt/nvim-clj/tools
COPY --from=bake /opt/nvim-clj/share /opt/nvim-clj/share
COPY config/ /opt/nvim-clj/config/
COPY versions.env /opt/nvim-clj/versions.env
COPY --chmod=0755 docker/entrypoint.sh /opt/nvim-clj/bin/entrypoint

ENV NVIM_CLJ_REVISION=${NVIM_CLJ_REVISION} \
    NVIM_CLJ_NREPL_VERSION=1.8.0 \
    NVIM_CLJ_CIDER_NREPL_VERSION=0.64.1

# The editor runs as the host user's uid, but the baked plugin repositories
# are owned by root; vim.pack runs git in them (e.g. to record a newly added
# plugin in the lockfile), which git refuses for repositories owned by
# someone else unless they are marked safe.
RUN for d in /opt/nvim-clj/share/site/pack/core/opt/*/; do \
      git config --system --add safe.directory "${d%/}"; \
    done

# Fail the build if the baked editor does not start cleanly.
RUN nvim --headless "+lua if #require('nvim_clj.util').errors > 0 then io.stderr:write(table.concat(require('nvim_clj.util').errors, '\n')) vim.cmd('cquit 1') end" +qall \
 && rm -rf "$HOME/.local/state/nvim-clj" "$HOME/.cache/nvim-clj" \
 && chmod -R a+rwX "$HOME"

WORKDIR /workspace
ENTRYPOINT ["/usr/bin/tini", "--", "/opt/nvim-clj/bin/entrypoint"]
CMD []
