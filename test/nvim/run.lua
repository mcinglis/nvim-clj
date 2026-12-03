-- Headless integration tests for the nvim-clj config.
--
--   NVIM_APPNAME=nvim-clj NVIM_CLJ_USER_DIR=test/fixtures/user \
--     nvim --headless -c 'luafile test/nvim/run.lua'
--
-- Runs inside the fully loaded distribution (after init.lua and plugins), so
-- it exercises exactly what a user gets. Environment:
--   NVIM_CLJ_TEST_FILTER=pat1,pat2 only run tests whose name matches a Lua pattern
--   NVIM_CLJ_TEST_JVM=1            also run tests that need Maven Central
--   NVIM_CLJ_TEST_SKIP_LSP=1       skip clojure-lsp tests
local script_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
local fixtures_src = vim.fs.normalize(script_dir .. '/../fixtures')

local results = { passed = 0, failed = 0, skipped = 0 }
local tests = {}

local function out(s)
  io.stdout:write(s .. '\n')
  io.stdout:flush()
end

local function test(name, fn, opts)
  table.insert(tests, { name = name, fn = fn, opts = opts or {} })
end

local function skip(reason)
  error({ skip = reason })
end

local function eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error(
      ('%sexpected %s, got %s'):format(msg and (msg .. ': ') or '', vim.inspect(expected), vim.inspect(actual)),
      2
    )
  end
end

local function ok(cond, msg)
  if not cond then
    error(msg or 'assertion failed', 2)
  end
end

local function wait_for(ms, pred, what)
  local done = vim.wait(ms, pred, 100)
  if not done then
    error('timed out after ' .. ms .. 'ms waiting for ' .. (what or 'condition'), 2)
  end
end

local function lines(buf)
  return vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false)
end

-- Never block on interactive prompts (e.g. clojure-lsp's showMessageRequest
-- goes through vim.ui.select, which is a blocking picker).
local prompts = {}
vim.ui.select = function(items, opts, cb)
  table.insert(prompts, (opts and opts.prompt or '?') .. ' ' .. vim.inspect(items))
  out('# ui.select (auto-cancelled): ' .. prompts[#prompts]:gsub('\n', ' '))
  cb(nil, nil)
end
vim.ui.input = function(opts, cb)
  out('# ui.input (auto-cancelled): ' .. tostring(opts and opts.prompt))
  cb(nil)
end

-- Work on a throwaway copy of the fixtures.
local work = vim.fn.tempname() .. '-nvim-clj-test'
vim.fn.mkdir(work, 'p')
vim.system({ 'cp', '-R', fixtures_src .. '/.', work }):wait()
local function fixture(rel)
  return vim.fs.joinpath(work, rel)
end

-- Close file buffers between tests, but leave special buffers (REPL server
-- terminals, Conjure's log) alone, like a user switching files would.
local function wipe_files()
  vim.cmd.enew()
  local keep = vim.api.nvim_get_current_buf()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if b ~= keep and vim.api.nvim_buf_is_valid(b) and (vim.bo[b].buftype == '' or vim.bo[b].buftype == 'help') then
      pcall(vim.api.nvim_buf_delete, b, { force = true })
    end
  end
end

local function edit(path)
  wipe_files()
  vim.cmd.cd(vim.fn.fnameescape(vim.fs.dirname(path)))
  vim.cmd.edit(vim.fn.fnameescape(path))
  return vim.api.nvim_get_current_buf()
end

local function scratch(text, ft)
  wipe_files()
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = 'nofile'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, '\n'))
  vim.bo[buf].filetype = ft or 'clojure'
  return buf
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
test('starts without errors', function()
  eq({}, require('nvim_clj.util').errors)
  eq(' ', vim.g.mapleader)
  eq(',', vim.g.maplocalleader)
end)

test('all plugins are installed and loadable', function()
  eq({}, require('nvim_clj.plugins').missing())
  for _, mod in ipairs({ 'conjure.main', 'nvim-paredit', 'nvim-treesitter', 'mini.pick', 'mini.clue', 'mini.files' }) do
    ok(pcall(require, mod), 'cannot require ' .. mod)
  end
  ok(vim.fn.exists(':ConjureSchool') == 2, ':ConjureSchool missing')
  ok(vim.fn.exists(':CljJackIn') == 2, ':CljJackIn missing')
  ok(vim.fn.exists(':CljLsp') == 2, ':CljLsp missing')
end)

test('vim.pack lockfile matches installed revisions', function()
  local lock = vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath('config') .. '/nvim-pack-lock.json'), '\n'))
  for _, p in ipairs(vim.pack.get()) do
    eq(lock.plugins[p.spec.name].rev, p.rev, p.spec.name)
  end
end)

test('user overrides are loaded (pre.lua and init.lua)', function()
  if not vim.env.NVIM_CLJ_USER_DIR then
    skip('NVIM_CLJ_USER_DIR not set')
  end
  eq(true, vim.g.nvim_clj_user_pre_loaded)
  eq(true, vim.g.nvim_clj_user_post_loaded)
  eq('user test map', vim.fn.maparg('<leader>zz', 'n', false, true).desc)
end)

test('extra plugins in the user dir (pack/*/start) are loaded', function()
  if not vim.env.NVIM_CLJ_USER_DIR then
    skip('NVIM_CLJ_USER_DIR not set')
  end
  eq(true, vim.g.nvim_clj_user_pack_loaded)
end)

test('global keymaps are defined', function()
  for _, lhs in ipairs({ '<leader>ff', '<leader>fg', '<leader>e', '<leader>rj', '<leader>rq' }) do
    ok(vim.fn.maparg(lhs, 'n') ~= '', lhs .. ' not mapped')
  end
end)

---------------------------------------------------------------------------
-- Filetypes and tree-sitter
---------------------------------------------------------------------------
test('clojure filetypes are detected', function()
  local cases = {
    ['a.clj'] = 'clojure',
    ['a.cljs'] = 'clojure',
    ['a.cljc'] = 'clojure',
    ['a.bb'] = 'clojure',
    ['a.cljd'] = 'clojure',
    ['deps.edn'] = 'clojure',
    ['bb.edn'] = 'clojure',
  }
  for name, ft in pairs(cases) do
    eq(ft, vim.filetype.match({ filename = '/tmp/x/' .. name }), name)
  end
  local buf = edit(fixture('bb-app/script'))
  eq('clojure', vim.bo[buf].filetype, 'bb shebang script')
end)

test('tree-sitter parsers are installed', function()
  eq({}, require('nvim_clj.treesitter').missing())
end)

test('tree-sitter highlighting and folding are active for Clojure', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  ok(vim.treesitter.highlighter.active[buf] ~= nil, 'highlighter not active')
  local root = vim.treesitter.get_parser(buf):parse()[1]:root()
  eq('source', root:type())
  eq('expr', vim.wo.foldmethod)
end)

---------------------------------------------------------------------------
-- Structural editing
---------------------------------------------------------------------------
test('paredit: slurp and barf forwards', function()
  local buf = scratch('(foo (a b) c d)')
  local paredit = require('nvim-paredit')
  vim.api.nvim_win_set_cursor(0, { 1, 8 }) -- on `b`
  paredit.api.slurp_forwards()
  eq({ '(foo (a b c) d)' }, lines(buf))
  paredit.api.barf_forwards()
  eq({ '(foo (a b) c d)' }, lines(buf))
end)

test('paredit: raise form and drag element', function()
  local buf = scratch('(inc (dec x))')
  local paredit = require('nvim-paredit')
  vim.api.nvim_win_set_cursor(0, { 1, 6 }) -- on (dec x)
  paredit.api.raise_form()
  eq({ '(dec x)' }, lines(buf))
  buf = scratch('[a b c]')
  vim.api.nvim_win_set_cursor(0, { 1, 1 }) -- on a
  paredit.api.drag_element_forwards()
  eq({ '[b a c]' }, lines(buf))
end)

test('paredit default keys are mapped in clojure buffers', function()
  scratch('(a b)')
  ok(vim.fn.maparg('>)', 'n') ~= '', '>) not mapped')
  ok(vim.fn.maparg('<)', 'n') ~= '', '<) not mapped')
end)

test('gcc comments with ;;', function()
  local buf = scratch('(def x 1)')
  eq(';; %s', vim.bo[buf].commentstring)
end)

---------------------------------------------------------------------------
-- Jack-in command construction
---------------------------------------------------------------------------
test('jack-in detects project types', function()
  local j = require('nvim_clj.jackin')
  eq('deps', j.detect(fixture('deps-app')))
  eq('bb', j.detect(fixture('bb-app')))
  eq('bb', j.detect(fixture('scratch')))
  eq(fixture('deps-app'), j.root(fixture('deps-app/src/app/core.clj')))
end)

test('jack-in builds server commands', function()
  local j = require('nvim_clj.jackin')
  local cmd, writes = j.command('deps', 7888, { ':dev:test' })
  eq(true, writes)
  eq('clojure', cmd[1])
  eq('-Sdeps', cmd[2])
  ok(cmd[3]:find('nrepl/nrepl {:mvn/version "1.8.0"}', 1, true), cmd[3])
  ok(cmd[3]:find('cider/cider-nrepl {:mvn/version "0.64.1"}', 1, true), cmd[3])
  eq({ '-M:dev:test', '-m', 'nrepl.cmdline', '--port', '7888', '--middleware', '[cider.nrepl/cider-middleware]' }, vim.list_slice(cmd, 4))

  cmd = j.command('lein', 7888, { '+dev' })
  eq('lein', cmd[1])
  ok(vim.list_contains(cmd, '[cider/cider-nrepl "0.64.1"]'))
  eq({ 'with-profile', '+dev', 'repl', ':headless', ':host', 'localhost', ':port', '7888' }, vim.list_slice(cmd, #cmd - 7))

  cmd, writes = j.command('bb', 7888)
  eq({ 'bb', 'nrepl-server', 'localhost:7888' }, cmd)
  eq(false, writes)

  cmd = j.command('shadow', nil, { 'frontend' })
  eq({ 'npx', 'shadow-cljs' }, vim.list_slice(cmd, 1, 2))
  eq('frontend', cmd[#cmd])
end)

---------------------------------------------------------------------------
-- clojure-lsp
---------------------------------------------------------------------------
local function lsp_client(buf)
  wait_for(60000, function()
    return #vim.lsp.get_clients({ bufnr = buf, name = 'clojure_lsp' }) > 0
  end, 'clojure-lsp to attach')
  local client = vim.lsp.get_clients({ bufnr = buf, name = 'clojure_lsp' })[1]
  wait_for(120000, function()
    return client.initialized
  end, 'clojure-lsp to initialize')
  return client
end

local function lsp_test(name, fn)
  test(name, function()
    if vim.env.NVIM_CLJ_TEST_SKIP_LSP == '1' then
      skip('NVIM_CLJ_TEST_SKIP_LSP=1')
    end
    if vim.fn.executable('clojure-lsp') == 0 then
      error('clojure-lsp not on PATH')
    end
    fn()
  end)
end

lsp_test('clojure-lsp attaches with the project root and reports clj-kondo diagnostics', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  local client = lsp_client(buf)
  eq(fixture('deps-app'), client.root_dir)
  wait_for(120000, function()
    return #vim.diagnostic.get(buf) > 0
  end, 'diagnostics')
  local codes = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    codes[d.code or d.message] = true
  end
  ok(codes['unused-namespace'], 'expected unused-namespace, got ' .. vim.inspect(vim.tbl_keys(codes)))
  ok(codes['unused-binding'], 'expected unused-binding, got ' .. vim.inspect(vim.tbl_keys(codes)))
  ok(vim.fn.maparg('gd', 'n', false, true).desc == 'Go to definition (LSP)', 'gd not mapped to LSP')
end)

lsp_test('clojure-lsp go-to-definition resolves a local function', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  lsp_client(buf)
  -- cursor on `greet` inside -main
  local row
  for i, l in ipairs(lines(buf)) do
    if l:find('%(println %(greet') then
      row = i
    end
  end
  local col = lines(buf)[row]:find('greet') - 1
  local params = {
    textDocument = { uri = vim.uri_from_bufnr(buf) },
    position = { line = row - 1, character = col },
  }
  local res = vim.lsp.buf_request_sync(buf, 'textDocument/definition', params, 30000)
  local loc
  for _, r in pairs(res or {}) do
    loc = r.result and (r.result[1] or r.result)
  end
  ok(loc and loc.range, 'no definition result: ' .. vim.inspect(res))
  eq(4, loc.range.start.line, 'definition line of greet')
end)

lsp_test('clojure-lsp formatting (cljfmt) fixes indentation', function()
  local buf = edit(fixture('deps-app/src/app/messy.clj'))
  lsp_client(buf)
  vim.lsp.buf.format({ bufnr = buf, async = false, timeout_ms = 30000 })
  eq({ '(ns app.messy)', '', '(defn add [a b]', '  (+ a', '     b))' }, lines(buf))
end)

lsp_test(':CljLsp clean-ns removes unused requires', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  lsp_client(buf)
  wait_for(120000, function()
    return #vim.diagnostic.get(buf) > 0
  end, 'analysis')
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd('CljLsp clean-ns')
  wait_for(30000, function()
    return not table.concat(lines(buf), '\n'):find('clojure.set', 1, true)
  end, 'clean-ns to remove clojure.set')
  ok(table.concat(lines(buf), '\n'):find('[clojure.string :as str]', 1, true), 'clojure.string should stay')
end)

---------------------------------------------------------------------------
-- Conjure + nREPL
---------------------------------------------------------------------------
local function conjure_eval(buf, code, timeout)
  local result
  vim.api.nvim_buf_call(buf, function()
    require('conjure.eval')['eval-str']({
      code = code,
      origin = 'nvim-clj-test',
      ['on-result'] = function(r)
        result = r
      end,
    })
  end)
  if not vim.wait(timeout or 30000, function()
    return result ~= nil
  end, 100) then
    local log = {}
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_get_name(b):match('conjure%-log') then
        log = vim.list_slice(lines(b), math.max(1, #lines(b) - 15))
      end
    end
    error('no eval result for ' .. code .. '; Conjure log tail:\n' .. table.concat(log, '\n'), 2)
  end
  return vim.trim(result)
end

local function conjure_conn(buf)
  local conn
  vim.api.nvim_buf_call(buf, function()
    conn = require('conjure.client.clojure.nrepl.state').get('conn')
  end)
  return conn
end

test('Conjure auto-starts a babashka nREPL and evaluates code', function()
  if vim.fn.executable('bb') == 0 then
    error('bb not on PATH')
  end
  local buf = edit(fixture('bb-app/src/hello.clj'))
  -- Conjure tries the port file once when its Clojure client loads (an
  -- earlier test already did that); `,cf` runs the same action. With no
  -- port file it starts the babashka auto REPL.
  -- Conjure writes the auto REPL's .nrepl-port relative to Neovim's cwd at the
  -- time it starts; earlier tests changed directories, so restart it here
  -- (the same action as Conjure's auto_repl_restart mapping).
  vim.api.nvim_buf_call(buf, function()
    require('conjure.client.clojure.nrepl.auto-repl')['restart-auto-repl-proc']()
  end)
  -- Conjure connects lazily on the first evaluation.
  wait_for(10000, function()
    local proc
    vim.api.nvim_buf_call(buf, function()
      proc = require('conjure.client.clojure.nrepl.state').get('auto-repl-proc')
    end)
    return (proc and proc['running?']) or conjure_conn(buf) ~= nil
  end, 'the babashka auto REPL to start')
  vim.wait(500)
  eq('42', conjure_eval(buf, '(* 6 7)'))
  ok(conjure_conn(buf), 'Conjure should be connected after evaluating')
  eq('"BABASHKA"', conjure_eval(buf, '(clojure.string/upper-case "babashka")'))
  -- Conjure's REPL-backed doc/definition live under <localleader>; K/gd stay LSP.
  ok(vim.fn.maparg('<localleader>K', 'n') ~= '', ',K (Conjure doc) not mapped')
  ok(vim.fn.maparg('<localleader>ee', 'n') ~= '', ',ee (eval form) not mapped')
  -- Conjure's "Sponsored by @..." log line is removed (shown in the HUD otherwise).
  local log_bufs = vim.tbl_filter(function(b)
    return vim.api.nvim_buf_get_name(b):match('conjure%-log') ~= nil
  end, vim.api.nvim_list_bufs())
  ok(#log_bufs > 0, 'no Conjure log buffer')
  for _, b in ipairs(log_bufs) do
    local text = table.concat(lines(b), '\n')
    ok(not text:find('Sponsored by @', 1, true), 'sponsor line in the Conjure log:\n' .. text)
    ok(text:find('42', 1, true), 'eval result missing from the Conjure log:\n' .. text)
  end
end)

test('a killed auto REPL is cleaned up (Conjure on_exit shim)', function()
  eq(1, vim.fn.exists('*ConjureProcessOnExit'))
  local buf = edit(fixture('bb-app/src/hello.clj'))
  local proc
  vim.api.nvim_buf_call(buf, function()
    proc = require('conjure.client.clojure.nrepl.state').get('auto-repl-proc')
  end)
  if not proc then
    skip('no auto REPL running')
  end
  -- Without the shim the exit callback fails with E117 and Conjure keeps
  -- believing the dead process is running (so it never starts another one).
  vim.fn.jobstop(proc['job-id'])
  wait_for(10000, function()
    return proc['running?'] == false
  end, 'Conjure to notice the auto REPL exited')
end)

test('Conjure auto REPL is disabled in JVM projects', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  eq(false, vim.b[buf]['conjure#client#clojure#nrepl#connection#auto_repl#enabled'])
  vim.wait(1500)
  eq(nil, vim.uv.fs_stat(fixture('deps-app/.nrepl-port')), 'no bb REPL should start in a deps project')
end)

test(':CljJackIn bb starts a server, connects Conjure, evaluates, and cleans up', function()
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  local jackin = require('nvim_clj.jackin')
  local jacked = false
  vim.api.nvim_create_autocmd('User', {
    pattern = 'NvimCljJackedIn',
    once = true,
    callback = function()
      jacked = true
    end,
  })
  vim.cmd('CljJackIn bb')
  ok(jackin.state.job, 'no job started')
  wait_for(30000, function()
    return jacked
  end, 'jack-in to finish')
  local port = jackin.state.port
  eq(tostring(port), vim.trim(table.concat(vim.fn.readfile(fixture('deps-app/.nrepl-port')))))
  wait_for(10000, function()
    local c = conjure_conn(buf)
    return c and tonumber(c.port) == port
  end, 'Conjure to connect to the jack-in port')
  eq('"hi from jack-in"', conjure_eval(buf, '(str "hi from " "jack-in")'))
  vim.cmd('CljJackOut')
  wait_for(10000, function()
    return jackin.state.job == nil
  end, 'server to stop')
  eq(nil, vim.uv.fs_stat(fixture('deps-app/.nrepl-port')), 'port file should be removed')
end)

test(':CljJackIn deps starts a JVM nREPL with cider-nrepl (needs Maven Central)', function()
  if vim.env.NVIM_CLJ_TEST_JVM ~= '1' then
    skip('set NVIM_CLJ_TEST_JVM=1 (downloads from Maven Central)')
  end
  local buf = edit(fixture('deps-app/src/app/core.clj'))
  local jackin = require('nvim_clj.jackin')
  local jacked = false
  vim.api.nvim_create_autocmd('User', { pattern = 'NvimCljJackedIn', once = true, callback = function() jacked = true end })
  vim.cmd('CljJackIn')
  local server_buf = jackin.state.buf
  ok(jackin.state.job, 'no server job started')
  -- Stop waiting as soon as the server exits, and show what it printed.
  vim.wait(600000, function()
    return jacked or jackin.state.job == nil
  end, 200)
  if not jacked then
    local out = server_buf and vim.api.nvim_buf_is_valid(server_buf) and lines(server_buf) or {}
    error(('JVM REPL did not start (%s); server output:\n%s'):format(
      jackin.state.job and 'timed out' or 'server exited',
      table.concat(vim.tbl_filter(function(l) return l ~= '' end, out), '\n')
    ))
  end
  -- Conjure has already evaluated the buffer's `ns` form, which marks app.core
  -- as loaded, so a plain require would not load the file: reload it, as
  -- ,ef / ,eb would, then call into it.
  eq('nil', conjure_eval(buf, "(require 'app.core :reload)", 120000))
  eq('"Hello, Clojure!"', conjure_eval(buf, '(app.core/greet "clojure")', 30000))
  -- cider-nrepl middleware is active (Conjure uses it for docs, completion, tests).
  eq('true', conjure_eval(buf, "(boolean (find-ns 'cider.nrepl))", 30000))
  vim.cmd('CljJackOut')
  wait_for(30000, function()
    return jackin.state.job == nil
  end, 'server to stop')
end)

---------------------------------------------------------------------------
-- Health
---------------------------------------------------------------------------
test(':checkhealth nvim_clj reports no errors', function()
  wipe_files()
  vim.cmd('checkhealth nvim_clj')
  wait_for(60000, function()
    local text = table.concat(lines(0), '\n')
    return text:find('nvim%-clj: LSP') ~= nil
  end, 'health report')
  local text = table.concat(lines(0), '\n')
  ok(not text:find('ERROR'), 'health report has errors:\n' .. text)
  ok(text:find('clojure%-lsp: clojure%-lsp'), 'clojure-lsp version missing:\n' .. text)
end)

---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------
local filter = vim.env.NVIM_CLJ_TEST_FILTER
out(('# nvim-clj tests (%s, %s)'):format(vim.fn.has('nvim-0.12') == 1 and vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch or '?', require('nvim_clj.util').in_container() and 'container' or 'local'))
for i, t in ipairs(tests) do
  local selected = not filter
  for _, pat in ipairs(filter and vim.split(filter, ',', { trimempty = true }) or {}) do
    selected = selected or t.name:find(pat) ~= nil
  end
  if selected then
    local start = vim.uv.hrtime()
    local okk, err = xpcall(t.fn, function(e)
      if type(e) == 'table' and e.skip then
        return e
      end
      return debug.traceback(tostring(e), 2)
    end)
    local ms = math.floor((vim.uv.hrtime() - start) / 1e6)
    if okk then
      results.passed = results.passed + 1
      out(('ok %d - %s (%dms)'):format(i, t.name, ms))
    elseif type(err) == 'table' and err.skip then
      results.skipped = results.skipped + 1
      out(('ok %d - %s # SKIP %s'):format(i, t.name, err.skip))
    else
      results.failed = results.failed + 1
      out(('not ok %d - %s (%dms)'):format(i, t.name, ms))
      for _, l in ipairs(vim.split(err, '\n')) do
        out('#   ' .. l)
      end
    end
  end
end
out(('# passed %d, failed %d, skipped %d'):format(results.passed, results.failed, results.skipped))

-- Stop anything we started, then exit with a meaningful status.
pcall(function()
  require('nvim_clj.jackin').stop()
end)
for _, chan in ipairs(vim.api.nvim_list_chans()) do
  if chan.stream == 'job' and chan.id then
    pcall(vim.fn.jobstop, chan.id)
  end
end
vim.fn.delete(work, 'rf')
vim.cmd(results.failed > 0 and 'cquit 1' or 'qall!')
