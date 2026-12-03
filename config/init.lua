-- nvim-clj: a Neovim distribution for Clojure development.
--
-- Layout
--   lua/nvim_clj/plugins.lua     pinned plugin manifest (installed with the built-in vim.pack)
--   lua/nvim_clj/options.lua     editor defaults
--   lua/nvim_clj/ui.lua          statusline, notifications, key hints, clipboard
--   lua/nvim_clj/editor.lua      picker, file explorer, git signs
--   lua/nvim_clj/treesitter.lua  parsers, highlighting, folds
--   lua/nvim_clj/lsp.lua         clojure-lsp (config in lsp/clojure_lsp.lua)
--   lua/nvim_clj/clojure.lua     Conjure, paredit, rainbow delimiters, filetypes
--   lua/nvim_clj/jackin.lua      :CljJackIn - start an nREPL for the project and connect
--   lua/nvim_clj/keymaps.lua     global keymaps
--   lua/nvim_clj/user.lua        loads your overrides from $NVIM_CLJ_USER_DIR
--   lua/nvim_clj/health.lua      :checkhealth nvim_clj

if vim.fn.has('nvim-0.12') == 0 then
  vim.api.nvim_echo({ { 'nvim-clj requires Neovim 0.12 or newer', 'ErrorMsg' } }, true, {})
  return
end

vim.g.mapleader = ' '
vim.g.maplocalleader = ','

local util = require('nvim_clj.util')

util.load('nvim_clj.options')
util.load('nvim_clj.user').pre() -- user may tweak vim.g.nvim_clj_* before plugins load
util.load('nvim_clj.plugins').setup()
util.load('nvim_clj.ui')
util.load('nvim_clj.editor')
util.load('nvim_clj.treesitter').setup()
util.load('nvim_clj.lsp')
util.load('nvim_clj.clojure')
util.load('nvim_clj.keymaps')
util.load('nvim_clj.user').post()
