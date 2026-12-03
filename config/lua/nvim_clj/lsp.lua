-- Language server setup using Neovim's native LSP client (no nvim-lspconfig).
-- Neovim 0.11+ already provides these mappings when a server attaches:
--   K hover, grn rename, gra code action, grr references, gri implementation,
--   grt type definition, gO document symbols, <C-s> signature help (insert)
local util = require('nvim_clj.util')

local M = {}

-- clojure-lsp refactorings exposed through workspace/executeCommand.
-- See https://clojure-lsp.io/features/#refactorings
M.clojure_lsp_commands = {
  'add-import-to-namespace',
  'add-missing-import',
  'add-missing-libspec',
  'add-require-suggestion',
  'change-coll',
  'clean-ns',
  'create-function',
  'create-test',
  'cycle-coll',
  'cycle-keyword-auto-resolve',
  'cycle-privacy',
  'demote-fn',
  'destructure-keys',
  'drag-backward',
  'drag-forward',
  'expand-let',
  'extract-function',
  'extract-to-def',
  'get-in-all',
  'get-in-less',
  'get-in-more',
  'get-in-none',
  'inline-symbol',
  'introduce-let',
  'move-coll-entry-down',
  'move-coll-entry-up',
  'move-form',
  'move-to-let',
  'promote-fn',
  'resolve-macro-as',
  'restructure-keys',
  'sort-clauses',
  'sort-map',
  'suppress-diagnostic',
  'thread-first',
  'thread-first-all',
  'thread-last',
  'thread-last-all',
  'unwind-all',
  'unwind-thread',
}

--- Run a clojure-lsp refactoring at the cursor. Extra args are appended
--- (e.g. the new function name for extract-function).
function M.clojure_lsp_command(command, extra_args, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = 'clojure_lsp' })[1]
  if not client then
    vim.notify('clojure-lsp is not attached to this buffer', vim.log.levels.WARN)
    return
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local args = { vim.uri_from_bufnr(bufnr), cursor[1] - 1, cursor[2] }
  vim.list_extend(args, extra_args or {})
  client:exec_cmd({ title = command, command = command, arguments = args }, { bufnr = bufnr })
end

vim.api.nvim_create_user_command('CljLsp', function(opts)
  M.clojure_lsp_command(opts.fargs[1], vim.list_slice(opts.fargs, 2))
end, {
  nargs = '+',
  desc = 'Run a clojure-lsp refactoring at the cursor',
  complete = function(arglead)
    return vim.tbl_filter(function(c)
      return vim.startswith(c, arglead)
    end, M.clojure_lsp_commands)
  end,
})

vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('nvim_clj_lsp', { clear = true }),
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not client then
      return
    end
    local buf = ev.buf
    local function map(mode, lhs, rhs, desc)
      util.map(mode, lhs, rhs, desc, { buffer = buf })
    end

    if client:supports_method('textDocument/completion') and vim.g.nvim_clj_lsp_autocomplete ~= false then
      vim.lsp.completion.enable(true, client.id, buf, { autotrigger = true })
    end

    map('n', 'gd', vim.lsp.buf.definition, 'Go to definition (LSP)')
    map('n', 'gD', vim.lsp.buf.declaration, 'Go to declaration (LSP)')
    map({ 'n', 'x' }, '<leader>cf', function()
      vim.lsp.buf.format({ async = true })
    end, 'Format (cljfmt via clojure-lsp)')
    map({ 'n', 'x' }, '<leader>ca', vim.lsp.buf.code_action, 'Code action')
    map('n', '<leader>cr', vim.lsp.buf.rename, 'Rename symbol')
    map('n', '<leader>cl', vim.lsp.codelens.run, 'Run code lens')
    map('n', '<leader>th', function()
      vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = buf }), { bufnr = buf })
    end, 'Toggle inlay hints')

    if client.name == 'clojure_lsp' then
      map('n', '<leader>cn', function()
        M.clojure_lsp_command('clean-ns')
      end, 'Clean namespace')
      map('n', '<leader>cm', function()
        M.clojure_lsp_command('add-missing-libspec')
      end, 'Add missing require')
      map('n', '<leader>ct', function()
        M.clojure_lsp_command('thread-last-all')
      end, 'Thread last all')
      map('n', '<leader>cT', function()
        M.clojure_lsp_command('thread-first-all')
      end, 'Thread first all')
      map('n', '<leader>cu', function()
        M.clojure_lsp_command('unwind-all')
      end, 'Unwind thread')
      map('n', '<leader>ce', function()
        vim.ui.input({ prompt = 'Function name: ' }, function(name)
          if name and name ~= '' then
            M.clojure_lsp_command('extract-function', { name })
          end
        end)
      end, 'Extract function')
      map('n', '<leader>cc', function()
        M.clojure_lsp_command('cycle-coll')
      end, 'Cycle collection type')
    end
  end,
})

if vim.fn.executable('clojure-lsp') == 1 then
  vim.lsp.enable('clojure_lsp')
else
  table.insert(util.errors, 'clojure-lsp not found on PATH; LSP features disabled')
end

return M
