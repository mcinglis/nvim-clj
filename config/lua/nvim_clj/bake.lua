-- Build-time setup: install plugins and parsers so the image works offline.
-- Run as:  nvim --headless "+lua require('nvim_clj.bake').main()"
local M = {}

local function log(msg)
  io.stdout:write('[nvim-clj bake] ' .. msg .. '\n')
end

function M.run()
  -- Plugins were installed by vim.pack.add() while init.lua ran.
  local plugins = require('nvim_clj.plugins')
  local missing = plugins.missing()
  if #missing > 0 then
    error('plugins not installed: ' .. table.concat(missing, ', '))
  end
  log('plugins: ' .. table.concat(plugins.names(), ', '))

  require('nvim_clj.treesitter').install_sync()
  log('parsers: ' .. table.concat(require('nvim_clj.treesitter').parsers, ', '))

  -- Help tags, so :help conjure etc. work from a read-only data dir.
  local pack_dir = vim.fn.stdpath('data') .. '/site/pack/core/opt'
  for _, name in ipairs(plugins.names()) do
    local doc = pack_dir .. '/' .. name .. '/doc'
    if vim.fn.isdirectory(doc) == 1 then
      vim.cmd.helptags(vim.fn.fnameescape(doc))
    end
  end

  local errors = require('nvim_clj.util').errors
  if #errors > 0 then
    error('startup errors:\n' .. table.concat(errors, '\n'))
  end
end

function M.main()
  local ok, err = pcall(M.run)
  if not ok then
    io.stderr:write('[nvim-clj bake] FAILED: ' .. tostring(err) .. '\n')
    vim.cmd('cquit 1')
  end
  log('done')
  vim.cmd('qall!')
end

return M
