local util = require('nvim_clj.util')
local map = util.map

-- General
map('n', '<Esc>', '<cmd>nohlsearch<CR>', 'Clear search highlight')
map('t', '<Esc><Esc>', '<C-\\><C-n>', 'Leave terminal mode')
for _, k in ipairs({ 'h', 'j', 'k', 'l' }) do
  map('n', '<C-' .. k .. '>', '<C-w>' .. k, 'Go to window ' .. k)
end
map('n', '<leader>w', '<cmd>write<CR>', 'Write buffer')
map('n', '<leader>q', '<cmd>quit<CR>', 'Quit window')
map('n', '<leader>x', vim.diagnostic.setloclist, 'Diagnostics to location list')

-- Find (mini.pick / mini.extra)
local function pick(fn, ...)
  local args = { ... }
  return function()
    local ok, picker = pcall(require, 'mini.pick')
    if not ok then
      vim.notify('mini.pick is not available', vim.log.levels.WARN)
      return
    end
    fn(picker, unpack(args))
  end
end
local function extra(name, opts)
  return function()
    require('mini.extra').pickers[name](opts)
  end
end
map('n', '<leader><leader>', pick(function(p) p.builtin.files() end), 'Find files')
map('n', '<leader>ff', pick(function(p) p.builtin.files() end), 'Files')
map('n', '<leader>fg', pick(function(p) p.builtin.grep_live() end), 'Live grep')
map('n', '<leader>fw', pick(function(p) p.builtin.grep({ pattern = vim.fn.expand('<cword>') }) end), 'Grep word')
map('n', '<leader>fb', pick(function(p) p.builtin.buffers() end), 'Buffers')
map('n', '<leader>fh', pick(function(p) p.builtin.help() end), 'Help')
map('n', '<leader>fr', pick(function(p) p.builtin.resume() end), 'Resume last picker')
map('n', '<leader>fo', extra('oldfiles'), 'Recent files')
map('n', '<leader>fd', extra('diagnostic'), 'Diagnostics')
map('n', '<leader>fk', extra('keymaps'), 'Keymaps')
map('n', '<leader>fs', extra('lsp', { scope = 'document_symbol' }), 'Document symbols')
map('n', '<leader>fS', extra('lsp', { scope = 'workspace_symbol' }), 'Workspace symbols')
map('n', '<leader>fR', extra('lsp', { scope = 'references' }), 'References')

-- Files
map('n', '<leader>e', function()
  local ok, files = pcall(require, 'mini.files')
  if not ok then
    return vim.cmd('Explore')
  end
  local path = vim.api.nvim_buf_get_name(0)
  if path == '' or not vim.uv.fs_stat(path) then
    path = vim.fn.getcwd()
  end
  files.open(path, true)
end, 'File explorer')

-- Git
map('n', '<leader>gd', function() require('mini.diff').toggle_overlay(0) end, 'Toggle diff overlay')
map('n', '<leader>gb', '<cmd>vertical Git blame -- %<CR>', 'Blame file')
map('n', '<leader>gl', '<cmd>Git log --oneline -30<CR>', 'Log')
map('n', '<leader>gs', '<cmd>Git status<CR>', 'Status')
map('n', '<leader>gc', extra('git_commits'), 'Pick commits')
map('n', '<leader>gh', extra('git_hunks'), 'Pick hunks')

-- REPL
local jackin = require('nvim_clj.jackin')
map('n', '<leader>rj', function() jackin.start() end, 'Jack in (start nREPL + connect)')
map('n', '<leader>rq', function() jackin.stop() end, 'Jack out (stop nREPL)')
map('n', '<leader>rb', function() jackin.start({ kind = 'bb' }) end, 'Start babashka nREPL')
map('n', '<leader>rc', '<cmd>ConjureConnect<CR>', 'Connect (.nrepl-port)')
map('n', '<leader>rl', '<cmd>ConjureLogSplit<CR>', 'Open REPL log')
map('n', '<leader>rt', function()
  local buf = jackin.state.buf
  if buf and vim.api.nvim_buf_is_valid(buf) then
    vim.cmd('botright 12split')
    vim.api.nvim_win_set_buf(0, buf)
  else
    vim.notify('nvim-clj: no jacked-in REPL terminal')
  end
end, 'Show nREPL server terminal')
map('n', '<leader>rs', '<cmd>ConjureSchool<CR>', 'Conjure interactive tutorial')

-- Toggles
map('n', '<leader>td', function()
  vim.diagnostic.enable(not vim.diagnostic.is_enabled())
end, 'Toggle diagnostics')
map('n', '<leader>tw', function() vim.wo.wrap = not vim.wo.wrap end, 'Toggle wrap')
