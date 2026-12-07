-- hyprlua prelude: a stand-in for Hyprland's `hl` table. Running hyprland.lua against it records what the config
-- asks for (options, binds, rules, curves, animations, autostart) and __hl_dump() prints that as JSON for
-- Caelestia for Windows (services/HyprConf.qml). Names and argument shapes follow Hyprland's Lua API
-- (src/config/lua/bindings in hyprwm/Hyprland).

local R = { options = {}, binds = {}, execOnce = {}, rules = {}, workspaceRules = {}, layerRules = {}, curves = {},
            animations = {}, env = {}, monitors = {}, devices = {}, gestures = {}, submaps = {}, notes = {}, unbinds = {}, dispatches = {} }
local inStart = false

local function note(text, why) R.notes[#R.notes + 1] = { text = text, why = why } end

-- hyprlua.exe takes os.execute / io.popen away (a config is read here, never run as a program), but Linux configs
-- probe the machine with them (Ryoku: io.popen over /sys/class/drm). Nil made the whole config fail; these act like
-- a command that printed nothing and failed, which is what those probes find on Windows anyway.
local function deadHandle()
  local h = {}
  function h:read(fmt) fmt = fmt or "l"; if fmt == "a" or fmt == "*a" then return "" end return nil end
  function h:lines() return function() return nil end end
  function h:close() return nil, "exit", 127 end
  function h:write() return h end
  function h:flush() return h end
  function h:setvbuf() return true end
  function h:seek() return nil, "not supported" end
  return h
end
io.popen = function(cmd) note("io.popen(" .. tostring(cmd):sub(1, 60) .. ")", "commands are not run while reading a config") return deadHandle() end
os.execute = function(cmd) if cmd == nil then return false end return nil, "exit", 127 end

-- ---------------------------------------------------------------- dispatcher descriptors
-- hl.dsp.window.close() returns a value describing the call; it becomes the Lua call text the port's
-- Hyprland dispatcher understands ("hl.dsp.window.close()", "hl.dsp.focus({ workspace = 1 })").
local function lit(v)
  local t = type(v)
  if t == "string" then return string.format("%q", v) end
  if t == "number" or t == "boolean" then return tostring(v) end
  if t == "table" then
    local parts, n = {}, #v
    for i = 1, n do parts[#parts + 1] = lit(v[i]) end
    local keys = {}
    for k in pairs(v) do if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. " = " .. lit(v[k]) end
    return "{ " .. table.concat(parts, ", ") .. " }"
  end
  return "nil"
end

local DSP = {}
-- like Hyprland, a descriptor is callable: hl.dsp.window.close()() runs it (recorded as a dispatch here)
DSP.__call = function(self) R.dispatches[#R.dispatches + 1] = self.call; return true end
local function descriptor(name, args)
  local parts = {}
  for i = 1, args.n do parts[#parts + 1] = lit(args[i]) end
  return setmetatable({ __dsp = name, call = name .. "(" .. table.concat(parts, ", ") .. ")", args = args }, DSP)
end

local function namespace(prefix)
  return setmetatable({}, { __index = function(t, k)
    local name = prefix .. "." .. k
    local f = setmetatable({}, {
      __call = function(_, ...) return descriptor(name, table.pack(...)) end,
      __index = function(_, k2) return namespace(name)[k2] end })
    rawset(t, k, f)
    return f
  end })
end

-- ---------------------------------------------------------------- handles (rule:set_enabled(false) etc.)
local function handle(list, item)
  list[#list + 1] = item
  return setmetatable({}, { __index = function(_, k)
    if k == "set_enabled" then return function(_, on) item.enabled = on ~= false end end
    if k == "is_enabled" then return function() return item.enabled ~= false end end
    return function() return nil end
  end })
end

-- ---------------------------------------------------------------- options: hl.config({ general = { gaps_in = 5 } })
local function flatten(prefix, t)
  for k, v in pairs(t) do
    local key = prefix == "" and tostring(k) or (prefix .. ":" .. tostring(k))
    -- gradients and colour tables are values, not sections
    if type(v) == "table" and not (v.colors or v[1] ~= nil) then
      flatten(key, v)
    else
      if type(v) == "table" then
        local cols = v.colors or v
        local s = {}
        for i = 1, #cols do s[#s + 1] = tostring(cols[i]) end
        if v.angle then s[#s + 1] = tostring(v.angle) .. "deg" end
        v = table.concat(s, " ")
      elseif type(v) == "boolean" then v = v and "true" or "false"
      elseif type(v) == "number" then
        v = (math.type and math.type(v) == "integer" and v > 0xffffff) and string.format("0x%08x", v) or tostring(v)
      else v = tostring(v) end
      key = key:gsub(":col:", ":col."):gsub("^col:", "col.")
      R.options[key] = v
    end
  end
end

hl = {}
hl.dsp = namespace("hl.dsp")

function hl.config(t) if type(t) == "table" then flatten("", t) end end
function hl.get_config(key) return R.options[key] end
local currentSubmap = ""
local function keyId(k)
  local parts = {}
  for p in tostring(k):upper():gmatch("[^+%s]+") do parts[#parts + 1] = p end
  table.sort(parts)
  return table.concat(parts, "+")
end
local FUNCS, nextBindId = {}, 0
function hl.bind(keys, action, opts)
  nextBindId = nextBindId + 1
  local b = { keys = tostring(keys), opts = opts or {}, submap = currentSubmap, id = nextBindId }
  if getmetatable(action) == DSP then
    b.call = action.call; b.dsp = action.__dsp; b.argv = {}
    for i = 1, action.args.n do b.argv[i] = action.args[i] end
  elseif type(action) == "function" then b.luaFunction = true; FUNCS[nextBindId] = action
  else b.call = tostring(action) end
  return handle(R.binds, b)
end
-- like Hyprland: drops the binds on those keys made so far (in the submap being defined)
function hl.unbind(keys)
  local id = keyId(keys)
  for i = #R.binds, 1, -1 do
    if keyId(R.binds[i].keys) == id and (R.binds[i].submap or "") == currentSubmap then table.remove(R.binds, i) end
  end
end
function hl.define_submap(name, a, b)
  local fn = type(a) == "function" and a or b
  R.submaps[#R.submaps + 1] = name
  -- binds made inside fn belong to this submap
  local before = currentSubmap
  currentSubmap = tostring(name)
  if fn then local ok, e = pcall(fn); if not ok then note("submap " .. name, tostring(e)) end end
  currentSubmap = before
end
function hl.exec_cmd(cmd)
  if inStart then R.execOnce[#R.execOnce + 1] = tostring(cmd)
  else R.execOnce[#R.execOnce + 1] = tostring(cmd) end
end
function hl.on(event, fn)
  if event == "hyprland.start" and type(fn) == "function" then
    inStart = true
    local ok, e = pcall(fn)
    inStart = false
    if not ok then note("hl.on(hyprland.start)", tostring(e)) end
  else
    note("hl.on(" .. tostring(event) .. ")", "event handlers other than hyprland.start are not run yet")
  end
  return handle({}, {})
end
function hl.window_rule(t) return handle(R.rules, t or {}) end
function hl.layer_rule(t) return handle(R.layerRules, t or {}) end
function hl.workspace_rule(t) return handle(R.workspaceRules, t or {}) end
function hl.curve(name, t) R.curves[#R.curves + 1] = { name = name, def = t } end
function hl.animation(t) R.animations[#R.animations + 1] = t end
function hl.env(k, v) R.env[#R.env + 1] = { k = k, v = v } end
function hl.monitor(t) R.monitors[#R.monitors + 1] = t end
function hl.device(t) return handle(R.devices, t or {}) end
function hl.gesture(t) R.gestures[#R.gestures + 1] = t end
function hl.permission(...) note("hl.permission", "Windows has its own permissions") end
function hl.timer() return handle({}, {}) end
-- AetherWM runs these after `hyprctl eval` (a config file only records them)
function hl.dispatch(d) R.dispatches[#R.dispatches + 1] = (getmetatable(d) == DSP and d.call) or tostring(d) end
function hl.version() return { tag = "caelestia-windows", branch = "windows" } end
hl.plugin = { load = function(p) note("hl.plugin.load(" .. tostring(p) .. ")", "Hyprland plugins are Linux .so files") end }
hl.notification = { create = function() return handle({}, {}) end, get = function() return {} end }
-- ---------------------------------------------------------------- live state for bind functions
-- When AetherWM runs a bind's Lua function it writes its state (hyprctl -j clients/workspaces/monitors/...) to the
-- file in AETHER_HL_STATE, so hl.get_active_window() and friends answer like in Hyprland.
local function decode(s)
  local i = 1
  local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
  local val
  local function str()
    local out, j = {}, i + 1
    while true do
      local c = s:sub(j, j)
      if c == "" or c == '"' then i = j + 1; break end
      if c == "\\" then
        local e = s:sub(j + 1, j + 1)
        local map = { n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
        if e == "u" then
          local cp = tonumber(s:sub(j + 2, j + 5), 16) or 63
          out[#out + 1] = utf8.char(cp); j = j + 6
        else out[#out + 1] = map[e] or e; j = j + 2 end
      else out[#out + 1] = c; j = j + 1 end
    end
    return table.concat(out)
  end
  function val()
    ws()
    local c = s:sub(i, i)
    if c == "{" then
      local t = {}; i = i + 1; ws()
      if s:sub(i, i) == "}" then i = i + 1; return t end
      while true do
        ws(); local k = str(); ws(); i = i + 1 -- :
        t[k] = val(); ws()
        local d = s:sub(i, i); i = i + 1
        if d ~= "," then break end
      end
      return t
    elseif c == "[" then
      local t = {}; i = i + 1; ws()
      if s:sub(i, i) == "]" then i = i + 1; return t end
      while true do
        t[#t + 1] = val(); ws()
        local d = s:sub(i, i); i = i + 1
        if d ~= "," then break end
      end
      return t
    elseif c == '"' then return str()
    elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
    else
      local num = s:match("^-?[%d%.eE+-]+", i) or "0"
      i = i + #num
      return math.tointeger(tonumber(num)) or tonumber(num)
    end
  end
  local ok, v = pcall(val)
  return ok and v or nil
end

local STATE
local function state()
  if STATE ~= nil then return STATE end
  STATE = false
  local path = os.getenv("AETHER_HL_STATE")
  if path then
    local f = io.open(path, "rb")
    if f then STATE = decode(f:read("a")) or false; f:close() end
  end
  return STATE
end
local function list(k) local s = state(); return (s and s[k]) or {} end
local function one(k) local s = state(); local v = s and s[k]; if type(v) == "table" and next(v) == nil then return nil end; return v end
local function matchWindow(w, sel)
  if type(sel) == "table" then return sel.address ~= nil and w.address == sel.address end
  sel = tostring(sel or "")
  local kind, rest = sel:match("^(%w+):(.*)$")
  if not kind then return w.address == sel or (w.class or ""):find(sel) ~= nil end
  if kind == "address" then return w.address == rest end
  if kind == "class" then return (w.class or ""):find(rest) ~= nil end
  if kind == "title" then return (w.title or ""):find(rest) ~= nil end
  if kind == "initialclass" then return (w.initialClass or ""):find(rest) ~= nil end
  if kind == "initialtitle" then return (w.initialTitle or ""):find(rest) ~= nil end
  if kind == "pid" then return tostring(w.pid) == rest end
  if kind == "tag" then for _, t in ipairs(w.tags or {}) do if t == rest then return true end end end
  return false
end
local function wsMatch(ws, sel)
  if type(sel) == "table" then sel = sel.id or sel.name end
  return tostring(ws.id) == tostring(sel) or ws.name == tostring(sel) or ws.name == "name:" .. tostring(sel)
end
function hl.get_windows(f)
  local out = {}
  for _, w in ipairs(list("clients")) do
    if not f or ((f.workspace == nil or wsMatch(w.workspace or {}, f.workspace)) and (f.monitor == nil or tostring(w.monitor) == tostring(f.monitor))) then out[#out + 1] = w end
  end
  return out
end
function hl.get_window(sel) for _, w in ipairs(list("clients")) do if matchWindow(w, sel) then return w end end end
function hl.get_active_window() return one("activewindow") end
function hl.get_last_window() return one("lastwindow") end
function hl.get_urgent_window() for _, w in ipairs(list("clients")) do if w.urgent then return w end end end
function hl.get_workspaces() return list("workspaces") end
function hl.get_workspace(sel) for _, ws in ipairs(list("workspaces")) do if wsMatch(ws, sel) then return ws end end end
function hl.get_workspace_windows(sel)
  local out = {}
  for _, w in ipairs(list("clients")) do if wsMatch(w.workspace or {}, sel) then out[#out + 1] = w end end
  return out
end
function hl.get_active_workspace() return one("activeworkspace") end
function hl.get_last_workspace() return one("lastworkspace") end
function hl.get_active_special_workspace()
  local m = hl.get_active_monitor(); local sw = m and m.specialWorkspace
  if sw and sw.name and sw.name ~= "" then return sw end
end
function hl.get_monitors() return list("monitors") end
function hl.get_monitor(sel)
  for _, m in ipairs(list("monitors")) do if tostring(m.id) == tostring(sel) or m.name == tostring(sel) or m.description == tostring(sel) then return m end end
end
function hl.get_active_monitor() for _, m in ipairs(list("monitors")) do if m.focused then return m end end end
function hl.get_monitor_at(x, y)
  if type(x) == "table" then x, y = x.x or x[1], x.y or x[2] end
  for _, m in ipairs(list("monitors")) do
    if x >= m.x and y >= m.y and x < m.x + m.width and y < m.y + m.height then return m end
  end
end
function hl.get_cursor_pos() local c = one("cursor"); return c and { x = c.x, y = c.y } or nil end
function hl.get_monitor_at_cursor() local c = hl.get_cursor_pos(); return c and hl.get_monitor_at(c.x, c.y) end
function hl.get_current_submap() local s = state(); return (s and s.submap) or "" end
function hl.get_layers() return list("layers") end
function hl.get_devices() return one("devices") or {} end
function hl.get_loaded_plugins() return {} end
function hl.is_key_down(k) local s = state(); return s and s.keysdown and s.keysdown[tostring(k):upper()] == true or false end
function hl.get_scrolling_offset() return 0 end
setmetatable(hl, { __index = function(_, k)
  return function() note("hl." .. tostring(k), "not in the Windows port yet") end
end })

-- ---------------------------------------------------------------- JSON
local function json(v)
  local t = type(v)
  if t == "nil" then return "null" end
  if t == "boolean" then return v and "true" or "false" end
  if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "null" or tostring(v) end
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c)
      local map = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
      return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
  end
  if t == "function" then return '"<function>"' end
  if t == "table" then
    if getmetatable(v) == DSP then return json(v.call) end
    local n = #v
    local isArray = n > 0 or next(v) == nil
    if isArray then for k in pairs(v) do if type(k) ~= "number" then isArray = false break end end end
    local parts = {}
    if isArray then
      for i = 1, n do parts[#parts + 1] = json(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local val = v[k]; if val == nil then val = v[tonumber(k)] end
      parts[#parts + 1] = json(k) .. ":" .. json(val)
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "null"
end

function __hl_dump(err)
  if err then R.error = tostring(err) end
  io.write(json(R), "\n")
end

-- hyprlua.exe <config> --call-bind <id>: after the config ran, run bind <id>'s Lua function and print the
-- dispatches it made ({ dispatches, execOnce, error }) for AetherWM to carry out
function __hl_call_bind(id)
  R.dispatches = {}; R.execOnce = {}
  local f = FUNCS[tonumber(id)]
  local out = { dispatches = R.dispatches, execOnce = R.execOnce }
  if f then
    local ok, e = pcall(f)
    if not ok then out.error = tostring(e) end
  else
    out.error = "no Lua function bind " .. tostring(id)
  end
  io.write(json(out), "\n")
end
