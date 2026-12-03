local o = vim.opt

o.number = true
o.relativenumber = false
o.signcolumn = 'yes'
o.cursorline = true
o.mouse = 'a'
o.termguicolors = true
o.splitright = true
o.splitbelow = true
o.scrolloff = 5
o.sidescrolloff = 5
o.wrap = false
o.breakindent = true
o.undofile = true
o.ignorecase = true
o.smartcase = true
o.updatetime = 250
o.timeoutlen = 400
o.confirm = true
o.inccommand = 'split'
o.list = true
o.listchars = { tab = '» ', trail = '·', nbsp = '␣' }
o.expandtab = true
o.shiftwidth = 2
o.tabstop = 2
o.completeopt = { 'menuone', 'noselect', 'popup', 'fuzzy' }
o.pumheight = 15
o.foldlevelstart = 99
o.winborder = 'rounded'
o.showmode = false -- the statusline shows the mode

-- Treat Clojure-ish files as such, including babashka scripts.
vim.filetype.add({
  extension = { bb = 'clojure', cljd = 'clojure', cljr = 'clojure' },
  filename = { ['bb.edn'] = 'clojure', ['deps.edn'] = 'clojure', ['.clj-kondo/config.edn'] = 'clojure' },
  pattern = {
    ['.*'] = {
      function(_, bufnr)
        local first = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ''
        if first:match('^#!.*[/ ]bb%s*$') or first:match('^#!.*[/ ]bb%s') then
          return 'clojure'
        end
      end,
      { priority = -math.huge },
    },
  },
})

vim.diagnostic.config({
  severity_sort = true,
  underline = true,
  virtual_text = { spacing = 2, source = 'if_many' },
  float = { source = 'if_many' },
  signs = true,
})
