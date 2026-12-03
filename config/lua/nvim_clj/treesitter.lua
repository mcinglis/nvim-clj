-- Tree-sitter: Neovim provides highlighting/folding; nvim-treesitter (main
-- branch) provides parsers and queries. Parsers are compiled into
-- stdpath('data')/site/parser. In the container image that happens at build
-- time; in local mode missing parsers are compiled in the background on first
-- start (needs the tree-sitter CLI and a C compiler).
local util = require('nvim_clj.util')

local M = {}

-- Neovim itself bundles c, lua, vim, vimdoc, query and markdown parsers.
M.parsers = vim.g.nvim_clj_parsers
  or {
    'clojure',
    'java',
    'javascript',
    'json',
    'yaml',
    'toml',
    'html',
    'css',
    'sql',
    'bash',
    'dockerfile',
    'regex',
  }

function M.missing()
  local ok, ts = pcall(require, 'nvim-treesitter')
  if not ok then
    return M.parsers
  end
  local installed = ts.get_installed('parsers')
  return vim.tbl_filter(function(lang)
    return not vim.list_contains(installed, lang)
  end, M.parsers)
end

function M.can_build()
  return vim.fn.executable('tree-sitter') == 1
    and (vim.fn.executable('cc') == 1 or vim.fn.executable('gcc') == 1 or vim.fn.executable('clang') == 1)
end

--- nvim-treesitter downloads parser sources as GitHub archive tarballs. Some
--- proxies only allow plain git, so with NVIM_CLJ_PARSER_SOURCE=git we
--- shallow-fetch each parser's pinned revision with git and point
--- nvim-treesitter at the checkout (`install_info.path`).
M.git_paths = {}
function M.use_git_sources(langs)
  local parsers = require('nvim-treesitter.parsers')
  local base = vim.fs.joinpath(vim.fn.stdpath('cache'), 'nvim-clj', 'parser-src')
  for _, lang in ipairs(langs) do
    local info = parsers[lang] and parsers[lang].install_info
    if info and info.url and info.revision then
      local dir = vim.fs.joinpath(base, lang .. '-' .. info.revision)
      if not vim.uv.fs_stat(vim.fs.joinpath(dir, '.git', 'nvim-clj-done')) then
        vim.fn.delete(dir, 'rf')
        vim.fn.mkdir(dir, 'p')
        for _, cmd in ipairs({
          { 'git', 'init', '-q' },
          { 'git', 'fetch', '-q', '--depth', '1', info.url, info.revision },
          { 'git', '-c', 'advice.detachedHead=false', 'checkout', '-q', 'FETCH_HEAD' },
          { 'touch', '.git/nvim-clj-done' },
        }) do
          local r = vim.system(cmd, { cwd = dir, text = true }):wait(300000)
          if r.code ~= 0 then
            error(('git source for %s failed: %s\n%s'):format(lang, table.concat(cmd, ' '), r.stderr or ''))
          end
        end
      end
      M.git_paths[lang] = dir
    end
  end
  vim.api.nvim_create_autocmd('User', {
    pattern = 'TSUpdate',
    group = vim.api.nvim_create_augroup('nvim_clj_ts_git', { clear = true }),
    callback = function()
      local p = require('nvim-treesitter.parsers')
      for lang, dir in pairs(M.git_paths) do
        if p[lang] and p[lang].install_info then
          p[lang].install_info.path = dir
        end
      end
    end,
  })
end

--- Install parsers synchronously (used when building the image).
function M.install_sync(timeout_ms)
  local ts = require('nvim-treesitter')
  if vim.env.NVIM_CLJ_PARSER_SOURCE == 'git' then
    M.use_git_sources(M.missing())
  end
  local ok = ts.install(M.parsers, { summary = true, max_jobs = 4 }):wait(timeout_ms or 900000)
  local missing = M.missing()
  if not ok or #missing > 0 then
    error('nvim-clj: failed to install parsers: ' .. table.concat(missing, ', '))
  end
end

local function start(buf)
  local ft = vim.bo[buf].filetype
  local lang = vim.treesitter.language.get_lang(ft) or ft
  if not lang or lang == '' then
    return
  end
  -- language.add() returns nil when no parser is available.
  if not pcall(vim.treesitter.language.add, lang) or not vim.treesitter.language.add(lang) then
    return
  end
  if not pcall(vim.treesitter.start, buf, lang) then
    return
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win][0].foldmethod = 'expr'
    vim.wo[win][0].foldexpr = 'v:lua.vim.treesitter.foldexpr()'
  end
end

function M.setup()
  util.setup('nvim-treesitter', {})

  local group = vim.api.nvim_create_augroup('nvim_clj_treesitter', { clear = true })
  vim.api.nvim_create_autocmd('FileType', {
    group = group,
    callback = function(ev)
      start(ev.buf)
    end,
  })

  local auto = vim.g.nvim_clj_auto_install_parsers
  if auto == nil then
    auto = not util.in_container()
  end
  if auto then
    vim.api.nvim_create_autocmd('VimEnter', {
      group = group,
      once = true,
      callback = function()
        local missing = M.missing()
        if #missing == 0 then
          return
        end
        if not M.can_build() then
          vim.notify(
            'nvim-clj: tree-sitter parsers missing (' .. table.concat(missing, ', ') .. ').\n'
              .. 'Install the tree-sitter CLI and a C compiler, then run :TSInstall clojure',
            vim.log.levels.WARN
          )
          return
        end
        vim.notify('nvim-clj: compiling tree-sitter parsers: ' .. table.concat(missing, ', '))
        if vim.env.NVIM_CLJ_PARSER_SOURCE == 'git' then
          local ok, err = pcall(M.use_git_sources, missing)
          if not ok then
            vim.notify(tostring(err), vim.log.levels.ERROR)
            return
          end
        end
        require('nvim-treesitter').install(missing):await(function()
          vim.schedule(function()
            for _, buf in ipairs(vim.api.nvim_list_bufs()) do
              if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype ~= '' then
                start(buf)
              end
            end
          end)
        end)
      end,
    })
  end
end

return M
