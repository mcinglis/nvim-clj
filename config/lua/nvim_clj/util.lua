local M = {}

--- Error messages collected during startup (also shown by :checkhealth nvim_clj).
M.errors = {}

local stub = setmetatable({}, {
  __index = function()
    return function() end
  end,
})

--- require() a module, but never let one broken module stop the rest of the
--- distribution from loading. Returns the module, or a stub whose functions
--- are no-ops.
function M.load(name)
  local ok, mod = pcall(require, name)
  if ok then
    return mod == true and stub or mod
  end
  table.insert(M.errors, name .. ': ' .. tostring(mod))
  vim.schedule(function()
    vim.notify('nvim-clj: failed to load ' .. name .. '\n' .. tostring(mod), vim.log.levels.ERROR)
  end)
  return stub
end

--- Call setup() of a plugin module if it is available.
function M.setup(name, opts)
  local ok, mod = pcall(require, name)
  if not ok then
    table.insert(M.errors, name .. ': ' .. tostring(mod))
    return nil
  end
  if type(mod.setup) == 'function' then
    local ok2, err = pcall(mod.setup, opts or {})
    if not ok2 then
      table.insert(M.errors, name .. '.setup: ' .. tostring(err))
    end
  end
  return mod
end

function M.truthy_env(name, default)
  local v = vim.env[name]
  if v == nil or v == '' then
    return default
  end
  return not vim.tbl_contains({ '0', 'false', 'no', 'off' }, v:lower())
end

function M.in_container()
  return M.truthy_env('NVIM_CLJ_CONTAINER', false)
end

function M.map(mode, lhs, rhs, desc, opts)
  opts = vim.tbl_extend('force', { desc = desc, silent = true }, opts or {})
  vim.keymap.set(mode, lhs, rhs, opts)
end

return M
