-- :checkhealth nvim_clj
local M = {}

local function first_line(cmd)
  if vim.fn.executable(cmd[1]) == 0 then
    return nil
  end
  local ok, res = pcall(function()
    return vim.system(cmd, { text = true }):wait(20000)
  end)
  if not ok or not res then
    return '?'
  end
  local out = (res.stdout or '') .. (res.stderr or '')
  out = out:gsub('Picked up [%w_]+:[^\n]*\n', '')
  return vim.trim(vim.split(out, '\n')[1] or '')
end

M.tools = {
  { 'java', { 'java', '-version' }, required = true, why = 'runs Clojure (JVM)' },
  { 'clojure', { 'clojure', '--version' }, required = true, why = 'Clojure CLI (deps.edn projects)' },
  { 'clojure-lsp', { 'clojure-lsp', '--version' }, required = true, why = 'language server' },
  { 'bb', { 'bb', '--version' }, required = true, why = 'babashka: scripts and the zero-setup REPL' },
  { 'clj-kondo', { 'clj-kondo', '--version' }, why = 'linter CLI (clojure-lsp embeds its own)' },
  { 'lein', { 'lein', 'version' }, why = 'Leiningen (project.clj projects)', skip_version = true },
  { 'git', { 'git', '--version' }, required = true, why = 'plugins, gitlibs, mini.git' },
  { 'rg', { 'rg', '--version' }, why = 'fast file search and grep in the picker' },
  { 'npx', { 'npx', '--version' }, why = 'shadow-cljs projects' },
}

function M.check()
  local h = vim.health
  local util = require('nvim_clj.util')

  h.start('nvim-clj')
  h.info('image revision: ' .. (vim.env.NVIM_CLJ_REVISION or 'none (not in the container)'))
  h.info('mode: ' .. (util.in_container() and 'container' or 'local'))
  h.info('config: ' .. vim.fn.stdpath('config'))
  h.info('user overrides: ' .. require('nvim_clj.user').dir())
  if #util.errors == 0 then
    h.ok('started without errors')
  else
    for _, e in ipairs(util.errors) do
      h.warn(e)
    end
  end

  h.start('nvim-clj: tools')
  for _, t in ipairs(M.tools) do
    local name, cmd = t[1], t[2]
    if vim.fn.executable(cmd[1]) == 1 then
      local v = t.skip_version and vim.fn.exepath(cmd[1]) or first_line(cmd)
      h.ok(('%s: %s'):format(name, v))
    elseif t.required then
      h.error(('%s not found (%s)'):format(name, t.why))
    else
      h.info(('%s not found (optional: %s)'):format(name, t.why))
    end
  end

  h.start('nvim-clj: plugins')
  local plugins = require('nvim_clj.plugins')
  local missing = plugins.missing()
  for _, name in ipairs(plugins.names()) do
    if vim.list_contains(missing, name) then
      h.error(name .. ' is not installed')
    else
      h.ok(name)
    end
  end

  h.start('nvim-clj: tree-sitter parsers')
  local ts = require('nvim_clj.treesitter')
  local missing_parsers = ts.missing()
  if #missing_parsers == 0 then
    h.ok('installed: ' .. table.concat(ts.parsers, ', '))
  else
    local msg = 'missing: ' .. table.concat(missing_parsers, ', ')
    if vim.list_contains(missing_parsers, 'clojure') then
      h.error(msg, { 'paredit and Conjure form selection need the clojure parser', ':TSInstall clojure' })
    else
      h.warn(msg)
    end
    if not ts.can_build() then
      h.info('building parsers needs the tree-sitter CLI and a C compiler')
    end
  end

  h.start('nvim-clj: LSP')
  if vim.lsp.is_enabled and vim.lsp.is_enabled('clojure_lsp') then
    h.ok('clojure_lsp is enabled for: ' .. table.concat(vim.lsp.config.clojure_lsp.filetypes, ', '))
  else
    h.warn('clojure_lsp is not enabled')
  end
end

return M
