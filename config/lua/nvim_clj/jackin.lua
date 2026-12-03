-- :CljJackIn - start an nREPL server for the current project inside Neovim and
-- connect Conjure to it (the CIDER/Calva "jack-in" workflow).
--
--   :CljJackIn                 detect project type (deps.edn > project.clj >
--                              shadow-cljs.edn > bb.edn; babashka otherwise)
--   :CljJackIn deps :dev:test  Clojure CLI with aliases
--   :CljJackIn lein +dev       Leiningen with profiles
--   :CljJackIn shadow app      shadow-cljs watch <build>
--   :CljJackIn bb              babashka nREPL
--   :CljJackOut                stop it
--
-- The nREPL and cider-nrepl versions injected are configurable with
-- vim.g.nvim_clj_nrepl_version / vim.g.nvim_clj_cider_nrepl_version.
local M = {}

M.markers = {
  deps = 'deps.edn',
  lein = 'project.clj',
  shadow = 'shadow-cljs.edn',
  bb = 'bb.edn',
}
M.order = { 'deps', 'lein', 'shadow', 'bb' }
M.kinds = { 'deps', 'lein', 'shadow', 'bb' }

---@type {job: integer?, buf: integer?, kind: string?, root: string?, port: integer?, wrote_port_file: boolean?}
M.state = {}
M.hinted = {}

local function versions()
  return {
    nrepl = vim.g.nvim_clj_nrepl_version or vim.env.NVIM_CLJ_NREPL_VERSION or '1.8.0',
    cider = vim.g.nvim_clj_cider_nrepl_version or vim.env.NVIM_CLJ_CIDER_NREPL_VERSION or '0.64.1',
  }
end

--- Project root for a buffer or path: nearest directory with a project marker,
--- falling back to the git root, then the current directory.
function M.root(source)
  source = source or 0
  local markers = vim.tbl_values(M.markers)
  return vim.fs.root(source, markers) or vim.fs.root(source, '.git') or vim.fn.getcwd()
end

function M.detect(root)
  for _, kind in ipairs(M.order) do
    if vim.uv.fs_stat(vim.fs.joinpath(root, M.markers[kind])) then
      return kind
    end
  end
  return 'bb'
end

--- Path of an existing nREPL port file in root, if any.
function M.port_file(root)
  for _, rel in ipairs({ '.nrepl-port', '.shadow-cljs/nrepl.port' }) do
    local p = vim.fs.joinpath(root, rel)
    if vim.uv.fs_stat(p) then
      return p
    end
  end
end

--- Build the server command. `args` are extra words: aliases for deps
--- (":dev:test"), profiles for lein ("+dev"), the build id for shadow.
---@return string[] argv, boolean writes_port_file
function M.command(kind, port, args)
  args = args or {}
  local v = versions()
  if kind == 'deps' then
    local aliases = table.concat(args, '')
    if aliases == '' and vim.g.nvim_clj_jackin_aliases then
      aliases = vim.g.nvim_clj_jackin_aliases
    end
    local sdeps = ('{:deps {nrepl/nrepl {:mvn/version "%s"} cider/cider-nrepl {:mvn/version "%s"}}}'):format(
      v.nrepl,
      v.cider
    )
    return {
      'clojure',
      '-Sdeps',
      sdeps,
      '-M' .. aliases,
      '-m',
      'nrepl.cmdline',
      '--port',
      tostring(port),
      '--middleware',
      '[cider.nrepl/cider-middleware]',
    },
      true
  elseif kind == 'lein' then
    local cmd = {
      'lein',
      'update-in',
      ':dependencies',
      'conj',
      ('[nrepl/nrepl "%s"]'):format(v.nrepl),
      '--',
      'update-in',
      ':plugins',
      'conj',
      ('[cider/cider-nrepl "%s"]'):format(v.cider),
      '--',
    }
    if #args > 0 then
      vim.list_extend(cmd, { 'with-profile', table.concat(args, ',') })
    end
    vim.list_extend(cmd, { 'repl', ':headless', ':host', 'localhost', ':port', tostring(port) })
    return cmd, true
  elseif kind == 'shadow' then
    -- shadow-cljs picks its own nREPL port and writes .shadow-cljs/nrepl.port.
    return {
      'npx',
      'shadow-cljs',
      '-d',
      'nrepl/nrepl:' .. v.nrepl,
      '-d',
      'cider/cider-nrepl:' .. v.cider,
      'watch',
      args[1] or 'app',
    },
      true
  elseif kind == 'bb' then
    return { 'bb', 'nrepl-server', 'localhost:' .. port }, false
  end
  error('nvim-clj: unknown jack-in kind: ' .. tostring(kind))
end

function M.free_port()
  local tcp = assert(vim.uv.new_tcp())
  tcp:bind('127.0.0.1', 0)
  local port = tcp:getsockname().port
  tcp:close()
  return port
end

--- Call cb(true) once something accepts TCP connections on port.
local function when_listening(port, timeout_ms, cb)
  local deadline = vim.uv.now() + timeout_ms
  local timer = assert(vim.uv.new_timer())
  local busy = false
  timer:start(0, 300, function()
    if busy then
      return
    end
    if vim.uv.now() > deadline or not M.state.job then
      timer:stop()
      timer:close()
      vim.schedule(function()
        cb(false)
      end)
      return
    end
    busy = true
    local tcp = vim.uv.new_tcp()
    tcp:connect('127.0.0.1', port, function(err)
      tcp:close()
      busy = false
      if not err and not timer:is_closing() then
        timer:stop()
        timer:close()
        vim.schedule(function()
          cb(true)
        end)
      end
    end)
  end)
end

local function read_port(path)
  local f = io.open(path, 'r')
  if not f then
    return nil
  end
  local port = tonumber((f:read('*a') or ''):match('%d+'))
  f:close()
  return port
end

--- Connect Conjure to port, running the command in a Clojure buffer so
--- Conjure picks its Clojure client.
function M.connect(port)
  local target
  local cur = vim.api.nvim_get_current_buf()
  if vim.bo[cur].filetype == 'clojure' then
    target = cur
  else
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].filetype == 'clojure' then
        target = b
        break
      end
    end
  end
  if not target then
    -- Conjure connects via the port file when the first Clojure buffer opens.
    vim.notify(('nvim-clj: nREPL ready on port %d; open a Clojure file to connect'):format(port))
    return false
  end
  vim.api.nvim_buf_call(target, function()
    vim.cmd('ConjureConnect ' .. port)
  end)
  return true
end

---@param opts? {kind?: string, args?: string[], root?: string, timeout_ms?: integer, split?: boolean}
function M.start(opts)
  opts = opts or {}
  if M.state.job then
    vim.notify(('nvim-clj: a %s REPL is already running (port %s); :CljJackOut first'):format(
      M.state.kind,
      tostring(M.state.port)
    ), vim.log.levels.WARN)
    return
  end
  local root = opts.root or M.root(0)
  local kind = opts.kind or M.detect(root)
  local port = M.free_port()
  local cmd, writes_port_file = M.command(kind, port, opts.args)
  if vim.fn.executable(cmd[1]) == 0 then
    vim.notify(('nvim-clj: `%s` is not installed, cannot start a %s REPL'):format(cmd[1], kind), vim.log.levels.ERROR)
    return
  end

  local prev_win = vim.api.nvim_get_current_win()
  vim.cmd('botright 12new')
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].bufhidden = 'hide'
  M.state = { buf = buf, kind = kind, root = root, port = port }
  local job = vim.fn.jobstart(cmd, {
    term = true,
    cwd = root,
    on_exit = function(_, code)
      local st = M.state
      if st.wrote_port_file then
        local pf = vim.fs.joinpath(st.root, '.nrepl-port')
        if read_port(pf) == st.port then
          os.remove(pf)
        end
      end
      M.state = {}
      vim.schedule(function()
        vim.notify(('nvim-clj: %s REPL exited (%d)'):format(kind, code))
      end)
    end,
  })
  if job <= 0 then
    M.state = {}
    vim.notify('nvim-clj: failed to start: ' .. table.concat(cmd, ' '), vim.log.levels.ERROR)
    return
  end
  M.state.job = job
  pcall(vim.api.nvim_buf_set_name, buf, ('nREPL [%s] %s'):format(kind, root))
  if opts.split == false then
    vim.api.nvim_win_close(0, true)
  end
  if vim.api.nvim_win_is_valid(prev_win) then
    vim.api.nvim_set_current_win(prev_win)
  end
  vim.notify(('nvim-clj: starting %s nREPL: %s'):format(kind, table.concat(cmd, ' ')))

  local timeout = opts.timeout_ms or vim.g.nvim_clj_jackin_timeout_ms or 300000
  local function on_ready(ok)
    if not ok then
      if M.state.job then
        vim.notify('nvim-clj: timed out waiting for the nREPL server', vim.log.levels.ERROR)
      end
      return
    end
    if not writes_port_file then
      local pf = vim.fs.joinpath(root, '.nrepl-port')
      local f = io.open(pf, 'w')
      if f then
        f:write(tostring(M.state.port))
        f:close()
        M.state.wrote_port_file = true
      end
    end
    M.connect(M.state.port)
    vim.api.nvim_exec_autocmds('User', { pattern = 'NvimCljJackedIn', data = vim.deepcopy(M.state) })
  end

  if kind == 'shadow' then
    -- Wait for shadow-cljs to write its port file, then for the port.
    local pf = vim.fs.joinpath(root, '.shadow-cljs', 'nrepl.port')
    os.remove(pf)
    local deadline = vim.uv.now() + timeout
    local timer = assert(vim.uv.new_timer())
    timer:start(500, 500, vim.schedule_wrap(function()
      local p = read_port(pf)
      if p or vim.uv.now() > deadline or not M.state.job then
        timer:stop()
        timer:close()
        if p then
          M.state.port = p
          when_listening(p, timeout, on_ready)
        else
          on_ready(false)
        end
      end
    end))
  else
    when_listening(port, timeout, on_ready)
  end
  return M.state
end

function M.stop()
  if M.state.job then
    vim.fn.jobstop(M.state.job)
    return true
  end
  vim.notify('nvim-clj: no jacked-in REPL is running')
  return false
end

function M.create_commands()
  vim.api.nvim_create_user_command('CljJackIn', function(cmd)
    local kind, args = nil, cmd.fargs
    if args[1] and vim.list_contains(M.kinds, args[1]) then
      kind = args[1]
      args = vim.list_slice(args, 2)
    end
    M.start({ kind = kind, args = args })
  end, {
    nargs = '*',
    desc = 'Start an nREPL for this project and connect Conjure',
    complete = function(arglead, line)
      if #vim.split(line, '%s+') <= 2 then
        return vim.tbl_filter(function(k)
          return vim.startswith(k, arglead)
        end, M.kinds)
      end
      return {}
    end,
  })
  vim.api.nvim_create_user_command('CljJackOut', function()
    M.stop()
  end, { desc = 'Stop the REPL started by :CljJackIn' })
end

return M
