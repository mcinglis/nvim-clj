-- Clojure editing: Conjure (REPL), nvim-paredit (structural editing) and the
-- REPL start-up policy.
local util = require('nvim_clj.util')
local jackin = require('nvim_clj.jackin')

---------------------------------------------------------------------------
-- Conjure. These globals must be set before Conjure's plugin/ files run,
-- which happens after init.lua finishes.
---------------------------------------------------------------------------
local g = vim.g
local function default(key, value)
  if g[key] == nil then
    g[key] = value
  end
end

default('conjure#filetypes', { 'clojure' })
-- Keep K / gd for clojure-lsp (works without a REPL); Conjure's REPL-backed
-- versions move under <localleader>: ,K docs and ,gd definition.
default('conjure#mapping#doc_word', 'K')
default('conjure#mapping#def_word', 'gd')
default('conjure#log#wrap', true)
default('conjure#highlight#enabled', true)
default('conjure#extract#tree_sitter#enabled', true)
default('conjure#client#clojure#nrepl#eval#auto_require', true)
-- With no nREPL to connect to, Conjure starts a babashka nREPL ("auto REPL")
-- so evaluation works instantly in scratch files and bb scripts. Keep its
-- terminal out of the buffer list.
default('conjure#client#clojure#nrepl#connection#auto_repl#hidden', true)

-- Conjure v4.60.0 passes the *command* name "ConjureProcessOnExit" as
-- termopen()'s on_exit callback, which must be a function. Without this shim a
-- crashed or killed auto REPL is never cleaned up: E117 is shown, the stale
-- .nrepl-port stays behind and Conjure will not start a new one.
if vim.fn.exists('*ConjureProcessOnExit') == 0 then
  vim.cmd([[
    function! ConjureProcessOnExit(job_id, ...) abort
      call luaeval("require('conjure.process')['on-exit'](_A)", a:job_id)
    endfunction
  ]])
end

-- Conjure starts every REPL log buffer with a "; Sponsored by @<name> ❤"
-- line, which the HUD shows after evaluations; Conjure has no option for it.
-- Remove it unless vim.g.nvim_clj_conjure_sponsor_line = true.
local function strip_sponsor_line(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local first = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ''
  if first:match('^%S*%s*Sponsored by @') then
    vim.api.nvim_buf_set_lines(buf, 0, 1, false, {})
  end
end
vim.api.nvim_create_autocmd({ 'BufAdd', 'BufNew', 'BufNewFile', 'BufReadPost' }, {
  group = vim.api.nvim_create_augroup('nvim_clj_conjure_log', { clear = true }),
  pattern = '*conjure-log-*',
  callback = function(ev)
    if vim.g.nvim_clj_conjure_sponsor_line ~= true then
      -- Conjure writes the line right after creating the buffer.
      vim.schedule(function()
        strip_sponsor_line(ev.buf)
      end)
    end
  end,
})

local project_markers = { 'deps.edn', 'project.clj', 'shadow-cljs.edn' }

local group = vim.api.nvim_create_augroup('nvim_clj_clojure', { clear = true })

-- In a JVM/ClojureScript project a babashka REPL would only produce confusing
-- errors, so disable Conjure's auto REPL there and suggest :CljJackIn instead.
-- (This FileType autocmd is defined before Conjure's, so it runs first.)
vim.api.nvim_create_autocmd('FileType', {
  group = group,
  pattern = 'clojure',
  callback = function(ev)
    local root = vim.fs.root(ev.buf, project_markers)
    if root and g.nvim_clj_bb_auto_repl_in_projects ~= true then
      vim.b[ev.buf]['conjure#client#clojure#nrepl#connection#auto_repl#enabled'] = false
      if not jackin.hinted[root] and not jackin.port_file(root) then
        jackin.hinted[root] = true
        vim.schedule(function()
          vim.notify(
            ('nvim-clj: %s project detected. Start a REPL with :CljJackIn (<leader>rj).'):format(
              jackin.detect(root)
            )
          )
        end)
      end
    end
  end,
})

---------------------------------------------------------------------------
-- Structural editing
---------------------------------------------------------------------------
if g.nvim_clj_paredit ~= false then
  util.setup('nvim-paredit', {
    use_default_keys = true,
    cursor_behaviour = 'auto',
    indent = { enabled = true },
  })
end

---------------------------------------------------------------------------
-- Comment strings: `gcc` uses ;; for line comments in Clojure.
---------------------------------------------------------------------------
vim.api.nvim_create_autocmd('FileType', {
  group = group,
  pattern = 'clojure',
  callback = function(ev)
    vim.bo[ev.buf].commentstring = ';; %s'
  end,
})

jackin.create_commands()
