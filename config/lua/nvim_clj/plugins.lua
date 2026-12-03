-- Plugin manifest. Plugins are managed by Neovim's built-in `vim.pack`
-- (Neovim >= 0.12). Every plugin is pinned to a release tag or commit, and the
-- exact revisions are recorded in ../../nvim-pack-lock.json, which vim.pack
-- uses on first install. In the container image plugins are installed at build
-- time, so startup never touches the network.
local M = {}

local function gh(repo)
  return 'https://github.com/' .. repo
end

M.specs = {
  { src = gh('Olical/conjure'), version = 'v4.60.0' },
  { src = gh('julienvincent/nvim-paredit'), version = 'v1.2.0' },
  -- `main` is the Neovim 0.12 rewrite; it has no release tags, so pin a commit.
  { src = gh('nvim-treesitter/nvim-treesitter'), version = 'd3b72927d068ca6d30a7e2abf2eea660a14414a9' },
  { src = gh('nvim-mini/mini.nvim'), version = 'v0.18.0' },
}
-- Note: plugins are cloned with their git submodules, so prefer plugins
-- without them (rainbow-delimiters.nvim was dropped for pulling test-only
-- submodules from a second git host on every install).

function M.names()
  return vim.tbl_map(function(s)
    return s.name or s.src:match('[^/]+$')
  end, M.specs)
end

function M.missing()
  local dir = vim.fn.stdpath('data') .. '/site/pack/core/opt/'
  return vim.tbl_filter(function(name)
    return vim.fn.isdirectory(dir .. name) == 0
  end, M.names())
end

function M.setup()
  local missing = M.missing()
  if #missing > 0 then
    if vim.fn.executable('git') == 0 then
      error('nvim-clj: git is required to install plugins: ' .. table.concat(missing, ', '))
    end
    -- First run outside the container: install without the confirmation prompt
    -- (the same "just works" bootstrap that lazy.nvim-based starters use).
    vim.api.nvim_echo({ { 'nvim-clj: installing ' .. #missing .. ' plugins (first run)...', 'MoreMsg' } }, true, {})
  end
  local ok, err = pcall(vim.pack.add, M.specs, { confirm = false })
  if not ok then
    -- An error aborts vim.pack.add() before it loads anything, so load every
    -- plugin that is on disk ourselves (`packadd!` during startup, like
    -- vim.pack does) and keep the rest of the distribution working.
    local bang = vim.v.vim_did_enter == 0 and '! ' or ' '
    for _, name in ipairs(M.names()) do
      if not vim.list_contains(M.missing(), name) then
        pcall(vim.cmd, 'packadd' .. bang .. name)
      end
    end
    table.insert(require('nvim_clj.util').errors, 'vim.pack: ' .. tostring(err))
    vim.schedule(function()
      vim.notify('nvim-clj: vim.pack failed; loaded the plugins that are installed:\n' .. tostring(err), vim.log.levels.ERROR)
    end)
  end
end

return M
