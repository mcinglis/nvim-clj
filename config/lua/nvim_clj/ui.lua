local util = require('nvim_clj.util')

-- Colorscheme: Neovim's built-in default looks good in both dark and light
-- terminals. Override with NVIM_CLJ_COLORSCHEME or vim.g.nvim_clj_colorscheme.
local scheme = vim.g.nvim_clj_colorscheme or vim.env.NVIM_CLJ_COLORSCHEME
if scheme and scheme ~= '' then
  if not pcall(vim.cmd.colorscheme, scheme) then
    table.insert(util.errors, 'colorscheme not found: ' .. scheme)
  end
end

-- Icons need a Nerd Font in the terminal, so they are opt-in.
local icons = vim.g.nvim_clj_nerd_font
if icons == nil then
  icons = util.truthy_env('NVIM_CLJ_NERD_FONT', false)
end
if icons then
  local mini_icons = util.setup('mini.icons')
  if mini_icons then
    mini_icons.mock_nvim_web_devicons()
  end
end

util.setup('mini.statusline', { use_icons = icons and true or false })
util.setup('mini.notify', { lsp_progress = { enable = true, duration_last = 1000 } })
if package.loaded['mini.notify'] then
  vim.notify = require('mini.notify').make_notify()
end

-- Key hints (which-key style) for leader, localleader and builtin prefixes.
local ok, miniclue = pcall(require, 'mini.clue')
if ok then
  local function group(mode, keys, desc)
    return { mode = mode, keys = keys, desc = desc }
  end
  miniclue.setup({
    triggers = {
      { mode = 'n', keys = '<Leader>' },
      { mode = 'x', keys = '<Leader>' },
      { mode = 'n', keys = '<LocalLeader>' },
      { mode = 'x', keys = '<LocalLeader>' },
      { mode = 'n', keys = 'g' },
      { mode = 'x', keys = 'g' },
      { mode = 'n', keys = "'" },
      { mode = 'n', keys = '`' },
      { mode = 'n', keys = '"' },
      { mode = 'x', keys = '"' },
      { mode = 'i', keys = '<C-r>' },
      { mode = 'c', keys = '<C-r>' },
      { mode = 'n', keys = '<C-w>' },
      { mode = 'n', keys = 'z' },
      { mode = 'n', keys = '[' },
      { mode = 'n', keys = ']' },
    },
    clues = {
      miniclue.gen_clues.builtin_completion(),
      miniclue.gen_clues.g(),
      miniclue.gen_clues.marks(),
      miniclue.gen_clues.registers(),
      miniclue.gen_clues.windows(),
      miniclue.gen_clues.z(),
      miniclue.gen_clues.square_brackets(),
      group('n', '<Leader>f', '+find'),
      group('n', '<Leader>c', '+code'),
      group('n', '<Leader>g', '+git'),
      group('n', '<Leader>r', '+repl'),
      group('n', '<Leader>t', '+toggle'),
      -- Conjure (buffer-local, Clojure buffers)
      group('n', '<LocalLeader>c', '+connect'),
      group('n', '<LocalLeader>e', '+eval'),
      group('n', '<LocalLeader>ec', '+eval to comment'),
      group('n', '<LocalLeader>g', '+goto'),
      group('n', '<LocalLeader>l', '+log'),
      group('n', '<LocalLeader>r', '+refresh'),
      group('n', '<LocalLeader>s', '+session'),
      group('n', '<LocalLeader>t', '+test'),
      group('n', '<LocalLeader>v', '+view'),
    },
    window = { delay = 400, config = { width = 'auto' } },
  })
end

-- Clipboard. In the container there is no X11/Wayland clipboard, so copy
-- through the terminal with OSC 52 (works over SSH and in tmux with
-- `set -g set-clipboard on`). Pasting uses Neovim's own registers, because
-- OSC 52 paste is unsupported or prompts in most terminals.
if util.in_container() and vim.g.nvim_clj_clipboard ~= false then
  local osc52 = require('vim.ui.clipboard.osc52')
  local function paste()
    return { vim.fn.split(vim.fn.getreg(''), '\n'), vim.fn.getregtype('') }
  end
  vim.g.clipboard = {
    name = 'OSC 52 (nvim-clj)',
    copy = { ['+'] = osc52.copy('+'), ['*'] = osc52.copy('*') },
    paste = { ['+'] = paste, ['*'] = paste },
  }
end

-- Briefly highlight yanked text.
vim.api.nvim_create_autocmd('TextYankPost', {
  group = vim.api.nvim_create_augroup('nvim_clj_yank', { clear = true }),
  callback = function()
    vim.hl.on_yank({ timeout = 150 })
  end,
})
