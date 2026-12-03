-- clojure-lsp: https://clojure-lsp.io
-- Picked up automatically by vim.lsp.config() from the `lsp/` runtime directory.
---@type vim.lsp.Config
return {
  cmd = { 'clojure-lsp' },
  filetypes = { 'clojure', 'edn' },
  -- Nested list: these markers have equal priority; `.git` is the fallback.
  root_markers = {
    { 'deps.edn', 'project.clj', 'shadow-cljs.edn', 'bb.edn', 'build.boot', 'nbb.edn', 'project.edn' },
    '.git',
  },
  init_options = {
    ['ignore-classpath-directories'] = true,
  },
}
