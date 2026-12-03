local util = require('nvim_clj.util')

local pick = util.setup('mini.pick', {
  mappings = { choose_marked = '<C-q>' },
})
if pick then
  vim.ui.select = pick.ui_select
end
util.setup('mini.extra')

util.setup('mini.files', {
  windows = { preview = true, width_preview = 50 },
})

util.setup('mini.diff', {
  view = { style = 'sign', signs = { add = '+', change = '~', delete = '_' } },
})

util.setup('mini.git')
