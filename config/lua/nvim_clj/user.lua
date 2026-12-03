-- User overrides without forking the distribution.
--
-- Directory: $NVIM_CLJ_USER_DIR, default ~/.config/nvim-clj-user
-- (the launcher mounts that directory read-only into the container).
--
--   pre.lua     sourced before plugins load: set vim.g.nvim_clj_* options here
--   init.lua    sourced last: keymaps, options, autocommands
--   lua/, after/, ftplugin/, plugin/ ...   the directory is put on 'runtimepath'
--   pack/*/start/<plugin>   extra plugins (git clone them there); the
--                           directory is put on 'packpath', so this works in
--                           the container too, where it is mounted read-only
--
-- Options read by nvim-clj (set them in pre.lua):
--   vim.g.nvim_clj_colorscheme       = 'habamax'
--   vim.g.nvim_clj_nerd_font         = true
--   vim.g.nvim_clj_parsers           = { 'clojure', ... }
--   vim.g.nvim_clj_lsp_autocomplete  = false
--   vim.g.nvim_clj_paredit           = false
--   vim.g.nvim_clj_conjure_sponsor_line = true  -- keep Conjure's sponsor line
--   vim.g.nvim_clj_jackin_aliases    = ':dev:test'
local M = {}

function M.dir()
  local dir = vim.env.NVIM_CLJ_USER_DIR
  if not dir or dir == '' then
    local config_home = vim.env.XDG_CONFIG_HOME
    if not config_home or config_home == '' then
      config_home = vim.fs.joinpath(vim.env.HOME or '~', '.config')
    end
    dir = vim.fs.joinpath(config_home, 'nvim-clj-user')
  end
  return vim.fs.normalize(dir)
end

local function source(file)
  if vim.uv.fs_stat(file) then
    local ok, err = pcall(vim.cmd.source, vim.fn.fnameescape(file))
    if not ok then
      table.insert(require('nvim_clj.util').errors, file .. ': ' .. tostring(err))
      vim.schedule(function()
        vim.notify('nvim-clj: error in ' .. file .. '\n' .. tostring(err), vim.log.levels.ERROR)
      end)
    end
  end
end

function M.pre()
  local dir = M.dir()
  if vim.fn.isdirectory(dir) == 1 then
    vim.opt.runtimepath:prepend(dir)
    vim.opt.runtimepath:append(dir .. '/after')
    vim.opt.packpath:append(dir)
    source(dir .. '/pre.lua')
  end
end

function M.post()
  source(M.dir() .. '/init.lua')
end

return M
