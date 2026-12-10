-- Primal for Omarchy: one workspace, one app at a time.
--
-- Two things, loaded into Hyprland's own Lua config:
--
-- * A layout, `lua:primal`. On a Primal workspace the app you are on fills the
--   screen below the bar and every other window there waits off screen, so
--   nothing shows behind it, not even through a see-through window. Switching
--   apps is instant: the windows on a Primal workspace carry the "primal" tag,
--   and a window rule turns their animations off. Super + L cycles a workspace
--   through Omarchy's layouts and Primal.
--
-- * App keys. Every key on the app chord (Super + Shift + a key, by default)
--   that launches something goes to that app's window instead: the one you used
--   last, wherever it is, out of hiding too (Stayin' Alive, the scratchpad, the
--   dock). Only when the app has no window does the key launch it, on the Primal
--   workspace you use. Pressed again on the app, the key steps through its
--   windows. Which app a key belongs to is learned from the window its command
--   opens (a web app's is read from its address), never another key's, and kept
--   in ~/.local/state/primal/apps.
--
-- Load it from ~/.config/hypr/hyprland.lua before Omarchy's defaults, so it sees
-- their app keys (see the README). Options, in a table set before that line:
--
--   primal_options = {
--     app_keys = { "SUPER + SHIFT" },        -- chords whose launch keys go to the app
--     new_window_keys = { "SUPER + CTRL + ALT + SHIFT" },  -- chords that open a new window of it
--                                         -- ("MOD3 + SHIFT" with XKB's caps:hyper; see the README)
--     skip = { "SUPER + SHIFT + I" },        -- keys to leave as they are
--   }
--
-- Primal does nothing while the plugin is turned off in Omarchy: workspaces left
-- on Primal tile again, and the keys do what they did before.

local M = { version = "0.1.0" }

local PLUGIN_ID = "ja818.primal"
M.LAYOUT = "primal"
M.LAYOUT_NAME = "lua:primal"
M.TAG = "primal"

-- A key learns its app from a window that opens this many seconds after its
-- command ran, or from one its command focused within FOCUS_LEARN_MS.
local LEARN_SECONDS = 10
local FOCUS_LEARN_MS = 1500

local function getenv(name, fallback)
  local value = os.getenv(name)
  if value == nil or value == "" then
    return fallback
  end
  return value
end

local HOME = getenv("HOME", "")
local CONFIG_HOME = getenv("XDG_CONFIG_HOME", HOME .. "/.config")
local STATE_HOME = getenv("XDG_STATE_HOME", HOME .. "/.local/state")

M.paths = {
  shell = CONFIG_HOME .. "/omarchy/shell.json",
  learned = STATE_HOME .. "/primal/apps",
}

local source = debug and debug.getinfo and debug.getinfo(1, "S").source or ""
M.dir = source:match("^@(.*)/hypr/[^/]+$") or (CONFIG_HOME .. "/omarchy/plugins/" .. PLUGIN_ID)

local function shell_quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function pattern_escape(text)
  return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

local function hash(text)
  local h = 5381
  for i = 1, #text do
    h = (h * 33 + text:byte(i)) % 4294967296
  end
  return string.format("%08x", h)
end

M.hash = hash

-- ---------------------------------------------------------------- keys

local MOD_ALIASES = { CONTROL = "CTRL", WIN = "SUPER", LOGO = "SUPER", MOD4 = "SUPER" }

local function normalize_mods(list)
  local seen, mods = {}, {}
  for _, mod in ipairs(list) do
    local name = mod:upper()
    name = MOD_ALIASES[name] or name
    if not seen[name] then
      seen[name] = true
      table.insert(mods, name)
    end
  end
  table.sort(mods)
  return table.concat(mods, "+")
end

local function split_chord(text)
  local parts = {}
  for raw in text:gmatch("[^+]+") do
    local part = raw:match("^%s*(.-)%s*$")
    if part == "" then
      return nil
    end
    table.insert(parts, part)
  end
  return parts
end

-- "SUPER + SHIFT + K" -> { mods = "SHIFT+SUPER", key = "K", id = "SHIFT+SUPER+K" }
function M.parse_chord(keys)
  if type(keys) ~= "string" then
    return nil
  end
  local parts = split_chord(keys)
  if not parts or #parts < 2 then
    return nil
  end
  local key = table.remove(parts)
  local mods = normalize_mods(parts)
  return { mods = mods, key = key, id = mods .. "+" .. key:upper(), keys = keys }
end

-- "SUPER + SHIFT" -> "SHIFT+SUPER"
function M.parse_mods(text)
  if type(text) ~= "string" then
    return nil
  end
  local parts = split_chord(text)
  if not parts or #parts == 0 then
    return nil
  end
  return normalize_mods(parts)
end

-- The command a bind runs, for the dispatcher forms Omarchy's o.bind takes;
-- nil for anything that isn't a command (a menu, a panel, a Hyprland action).
function M.launch_command(dispatcher, description)
  if type(dispatcher) == "string" then
    return dispatcher
  end
  if type(dispatcher) == "function" then
    local commands = o and o.bind_commands
    return commands and commands[dispatcher] or nil
  end
  if type(dispatcher) ~= "table" then
    return nil
  end
  if dispatcher.omarchy then
    return "omarchy-launch-" .. dispatcher.omarchy
  elseif dispatcher.launch and dispatcher.focus then
    return "omarchy-launch-or-focus " .. shell_quote(dispatcher.focus) .. " " .. shell_quote("uwsm-app -- " .. dispatcher.launch)
  elseif dispatcher.launch then
    return "uwsm-app -- " .. dispatcher.launch
  elseif dispatcher.webapp and dispatcher.focus then
    return "omarchy-launch-or-focus-webapp " .. shell_quote(description or "") .. " " .. shell_quote(dispatcher.webapp)
  elseif dispatcher.webapp then
    return "omarchy-launch-webapp " .. shell_quote(dispatcher.webapp)
  elseif dispatcher.tui and dispatcher.focus then
    return "omarchy-launch-or-focus-tui " .. shell_quote(dispatcher.tui)
  elseif dispatcher.tui then
    return "omarchy-launch-tui " .. shell_quote(dispatcher.tui)
  end
  return nil
end

-- Omarchy's own utilities (toggles, menus, the input method...) open no app.
function M.is_app_command(command)
  if type(command) ~= "string" then
    return false
  end
  local first = command:match("^%s*(%S+)")
  if not first then
    return false
  end
  local name = first:gsub("^['\"]", ""):gsub("['\"]$", "")
  name = name:match("([^/]+)$") or name
  if name == "hyprctl" then
    return false
  end
  if name:match("^omarchy%-") and not name:match("^omarchy%-launch%-") then
    return false
  end
  return true
end

-- Shell words with where each one ends, for the launchers below.
local function words(command)
  local list, i, n = {}, 1, #command
  while i <= n do
    while i <= n and command:sub(i, i):match("%s") do
      i = i + 1
    end
    if i > n then
      break
    end
    local value, quote = {}, nil
    while i <= n do
      local c = command:sub(i, i)
      if quote then
        if c == quote then
          quote = nil
        elseif c == "\\" and quote == '"' and i < n then
          i = i + 1
          table.insert(value, command:sub(i, i))
        else
          table.insert(value, c)
        end
      elseif c == "'" or c == '"' then
        quote = c
      elseif c == "\\" and i < n then
        i = i + 1
        table.insert(value, command:sub(i, i))
      elseif c:match("%s") then
        break
      else
        table.insert(value, c)
      end
      i = i + 1
    end
    table.insert(list, { value = table.concat(value), stop = i - 1 })
  end
  return list
end

-- The command that opens a new window of the app: Omarchy's launch-or-focus
-- launchers without the focus.
function M.new_window_command(command)
  local list = words(command)
  local launcher = list[1] and (list[1].value:match("([^/]+)$") or list[1].value)
  local function rest(after)
    return (command:sub(list[after].stop + 1):gsub("^%s+", ""))
  end
  if launcher == "omarchy-launch-or-focus-webapp" and #list >= 3 then
    return "omarchy-launch-webapp " .. rest(2)
  elseif launcher == "omarchy-launch-or-focus-tui" and #list >= 2 then
    return "omarchy-launch-tui " .. rest(1)
  elseif launcher == "omarchy-launch-or-focus" and #list >= 2 then
    if list[3] then
      return list[3].value
    end
    return "uwsm-app -- " .. list[2].value
  end
  return command
end

-- A web app's window class follows from its address and browser profile, the
-- way Chromium names app windows: https://app.slack.com/client in the Default
-- profile is chrome-app.slack.com__client-Default.
function M.webapp_class_pattern(command)
  if type(command) ~= "string" or not command:find("webapp", 1, true) then
    return nil
  end
  local url = command:match("https?://[^%s'\"]+")
  if not url then
    return nil
  end
  local host, path = url:match("^https?://([^/?#]+)([^?#]*)")
  if not host then
    return nil
  end
  if path == "" then
    path = "/"
  end
  local name = host .. "_" .. path:gsub("/", "_")
  local profile = command:match("%-%-profile%-directory=['\"]?([^%s'\"]+)")
  return "^%a[%w]*%-" .. pattern_escape(name) .. "%-" .. (profile and pattern_escape(profile) or ".+") .. "$"
end

-- A web app also opens windows of its own at other addresses of its site: a
-- Zoom call from https://app.zoom.us/wc/home is chrome-app.zoom.us__wc_join_<id>-Default.
-- Those belong to the key of that site whose address is closest, by path
-- segment, and on a tie to the more general one: with only a Zoom key, every
-- Zoom window is Zoom's; with keys for https://x.com/ and
-- https://x.com/compose/post, the compose window is the second key's and the
-- rest the first's.
function M.webapp_site(command)
  if not M.webapp_class_pattern(command) then
    return nil
  end
  local url = command:match("https?://[^%s'\"]+")
  local host, path = url:match("^https?://([^/?#]+)([^?#]*)")
  local profile = command:match("%-%-profile%-directory=['\"]?([^%s'\"]+)")
  return {
    host = host,
    path = (path == "" and "/" or path):gsub("/", "_"),
    pattern = "^%a[%w]*%-" .. pattern_escape(host) .. "(_.*)%-" .. (profile and pattern_escape(profile) or ".+") .. "$",
  }
end

local function segments(path)
  local list = {}
  for segment in path:gmatch("[^_]+") do
    table.insert(list, segment)
  end
  return list
end

local function shared_segments(a, b)
  local n = 0
  while a[n + 1] and a[n + 1] == b[n + 1] do
    n = n + 1
  end
  return n
end

-- Whether a window of the app's site belongs to this key rather than to a
-- closer key of the same site.
local function site_matches(app, class)
  local path = class:match(app.site.pattern)
  if not path then
    return false
  end
  local window = segments(path)
  local best, best_shared, best_length
  local candidates = { app }
  for _, other in pairs(M.apps) do
    if other ~= app and other.site and other.site.host == app.site.host and class:match(other.site.pattern) then
      table.insert(candidates, other)
    end
  end
  for _, candidate in ipairs(candidates) do
    local key = segments(candidate.site.path)
    local shared = shared_segments(window, key)
    if not best or shared > best_shared or (shared == best_shared and #key < best_length) then
      best, best_shared, best_length = candidate.site.path, shared, #key
    end
  end
  return best == app.site.path
end

-- ---------------------------------------------------------------- learned apps

function M.load_learned(path)
  local learned = {}
  local file = io.open(path or M.paths.learned, "r")
  if not file then
    return learned
  end
  for line in file:lines() do
    local id, h, class = line:match("^([^\t]+)\t(%x+)\t([^\t]+)$")
    if id then
      learned[id] = { hash = h, class = class }
    end
  end
  file:close()
  return learned
end

function M.save_learned(learned, path)
  path = path or M.paths.learned
  local ids = {}
  for id in pairs(learned) do
    table.insert(ids, id)
  end
  table.sort(ids)
  local tmp = path .. ".tmp"
  local file = io.open(tmp, "w")
  if not file then
    os.execute("mkdir -p " .. shell_quote(path:match("^(.*)/[^/]*$") or "."))
    file = io.open(tmp, "w")
    if not file then
      return false
    end
  end
  for _, id in ipairs(ids) do
    file:write(id, "\t", learned[id].hash, "\t", learned[id].class, "\n")
  end
  file:close()
  return os.rename(tmp, path) ~= nil
end

M.learned = {}
M.apps = {}

function M.register_app(chord, description, command)
  local app = {
    id = chord.id,
    keys = chord.keys,
    description = description,
    command = command,
    new_command = M.new_window_command(command),
    pattern = M.webapp_class_pattern(command),
    site = M.webapp_site(command),
    hash = hash(command),
  }
  M.apps[app.id] = app
  return app
end

-- Whether a window class is another key's app: a web app key's, by its address, or (unless
-- only addresses count) one that another key learned. Keys that run the same command share it.
local function claimed(app, class, by_address)
  for _, other in pairs(M.apps) do
    if other ~= app and other.hash ~= app.hash and (other.pattern or not by_address) and M.matches(other, class) then
      return true
    end
  end
  return false
end

-- The class this key learned, as long as it still runs the command it learned it from and no
-- web app key's address claims it (a lesson from before keys checked that is learned again).
function M.learned_class(app)
  local learned = M.learned[app.id]
  if learned and learned.hash == app.hash and not claimed(app, learned.class, true) then
    return learned.class
  end
end

function M.matches(app, class)
  if type(class) ~= "string" or class == "" then
    return false
  end
  if app.site then
    return site_matches(app, class)
  end
  if app.pattern then
    return class:match(app.pattern) ~= nil
  end
  return M.learned_class(app) == class
end

-- Whether the key now knows this class as its app. Never another key's: an app that starts slowly
-- is not mistaken for another key's window opening or taking focus meanwhile.
function M.learn(app, class)
  if app.pattern or type(class) ~= "string" or class == "" or class:find("[\t\n]") then
    return false
  end
  if M.learned_class(app) == class then
    return true
  end
  if claimed(app, class, false) then
    return false
  end
  M.learned[app.id] = { hash = app.hash, class = class }
  M.save_learned(M.learned)
  return true
end

local function address_number(window)
  return tonumber(window.address) or 0
end

-- Which of the app's windows a key goes to: the one used last; pressed on the
-- app, the next one, in a fixed order so a third window is reached too.
function M.choose(app, windows, active)
  if #windows == 0 then
    return nil
  end
  if active and M.matches(app, active.class) then
    local sorted = {}
    for _, window in ipairs(windows) do
      table.insert(sorted, window)
    end
    table.sort(sorted, function(a, b) return address_number(a) < address_number(b) end)
    for i, window in ipairs(sorted) do
      if window.address == active.address then
        return sorted[i % #sorted + 1]
      end
    end
  end
  local best, best_history
  for _, window in ipairs(windows) do
    local history = window.focus_history_id
    if type(history) ~= "number" or history < 0 then
      history = math.huge
    end
    if not best or history < best_history then
      best, best_history = window, history
    end
  end
  return best
end

-- ---------------------------------------------------------------- the layout

local front = {} -- workspace id -> address of the window in front
local wanted = {} -- workspace id -> address an app key is bringing in front

function M.is_primal(workspace)
  return workspace ~= nil and not workspace.special and workspace.tiled_layout == M.LAYOUT_NAME
end

-- The target in front: one an app key asked for, else the focused window,
-- else the one that was in front, else the one used last.
function M.pick(targets, want, kept)
  local by_address = {}
  for _, target in ipairs(targets) do
    if target.window then
      by_address[target.window.address] = target
    end
  end
  if want and by_address[want] then
    return by_address[want]
  end
  for _, target in ipairs(targets) do
    if target.window and target.window.active then
      return target
    end
  end
  if kept and by_address[kept] then
    return by_address[kept]
  end
  local best, best_history
  for _, target in ipairs(targets) do
    local history = target.window and target.window.focus_history_id
    if type(history) == "number" and history >= 0 and (not best or history < best_history) then
      best, best_history = target, history
    end
  end
  return best or targets[#targets]
end

-- Off screen, below the monitor, at the size of the one in front, so a window
-- coming in front is not resized. Hyprland draws a tiled window only on its own
-- workspace's monitor, so a monitor below never shows it.
function M.away_box(area)
  return { x = area.x, y = area.y + area.h * 2 + 200, w = area.w, h = area.h }
end

local function has_tag(window, tag)
  for _, name in ipairs(type(window.tags) == "table" and window.tags or {}) do
    if name == tag or name == tag .. "*" then
      return true
    end
  end
  return false
end

local function set_tag(address, on)
  hl.dispatch(hl.dsp.window.tag({ tag = (on and "+" or "-") .. M.TAG, window = "address:" .. address }))
end

local function workspace_of(targets)
  for _, target in ipairs(targets) do
    local window = target.window
    if window and window.workspace and window.workspace.id then
      return window.workspace.id
    end
  end
end

function M.recalculate(ctx)
  local targets = ctx.targets
  if #targets == 0 then
    return
  end
  local id = workspace_of(targets)
  local chosen = M.pick(targets, id and wanted[id], id and front[id])
  if id and chosen.window then
    front[id] = chosen.window.address
  end

  local area = ctx.area
  local away = M.away_box(area)
  local untagged = {}
  for _, target in ipairs(targets) do
    target:place(target == chosen and area or away)
    if target.window and not has_tag(target.window, M.TAG) then
      table.insert(untagged, target.window.address)
    end
  end

  -- A window that arrived without the tag gets it on the next tick, outside the layout pass.
  if #untagged > 0 then
    hl.timer(function()
      for _, address in ipairs(untagged) do
        set_tag(address, true)
      end
    end, { timeout = 1, type = "oneshot" })
  end
end

function M.layout_msg(_, message)
  -- "front" puts the focused window in front; anything else (Super + J's
  -- togglesplit, say) has no meaning here and is let go quietly.
  return true
end

-- Windows on a Primal workspace carry the tag, and only those.
function M.sync_workspace(workspace)
  if not workspace or workspace.special or not workspace.id then
    return
  end
  local primal = M.is_primal(workspace)
  for _, window in ipairs(hl.get_workspace_windows(tostring(workspace.id)) or {}) do
    if has_tag(window, M.TAG) ~= primal then
      set_tag(window.address, primal)
    end
  end
end

function M.sync()
  local primal = {}
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if workspace.id then
      primal[workspace.id] = M.is_primal(workspace)
    end
  end
  for _, window in ipairs(hl.get_windows() or {}) do
    local workspace = window.workspace
    local on = workspace ~= nil and workspace.id ~= nil and primal[workspace.id] == true
    if has_tag(window, M.TAG) ~= on then
      set_tag(window.address, on)
    end
  end
end

-- ---------------------------------------------------------------- moving between apps

local last_primal = {} -- monitor name -> the Primal workspace used last there

local function workspace_by_id(id)
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if workspace.id == id then
      return workspace
    end
  end
end

-- Where apps live: the workspace you are on if it is Primal, else the Primal
-- workspace used last on this monitor, else the one you are on.
function M.home_workspace()
  local current = hl.get_active_workspace()
  if not current then
    return nil
  end
  if M.is_primal(current) then
    return current.id
  end
  local monitor = current.monitor and current.monitor.name
  local last = monitor and last_primal[monitor]
  if last then
    local workspace = workspace_by_id(last)
    if not workspace or M.is_primal(workspace) then
      return last
    end
    last_primal[monitor] = nil
  end
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if M.is_primal(workspace) and workspace.monitor and workspace.monitor.name == monitor then
      return workspace.id
    end
  end
  return current.id
end

local function focus_workspace(id)
  hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
end

-- Bring a window in front and focus it. One in hiding (a special workspace)
-- comes to the home workspace first. On a Primal workspace it is put in front
-- before focus lands, so the pointer Hyprland warps to it stays on screen.
function M.show(window)
  local workspace = window.workspace
  local target = workspace and workspace.id
  if workspace and workspace.special then
    target = M.home_workspace()
    if not target then
      return
    end
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(target), follow = false, window = "address:" .. window.address }))
    local open = hl.get_active_special_workspace()
    if open and open.name == workspace.name then
      hl.dispatch(hl.dsp.workspace.toggle_special((workspace.name:gsub("^special:", ""))))
    end
  end

  local current = hl.get_active_workspace()
  local destination = target and workspace_by_id(target)
  if target and (not destination or M.is_primal(destination)) then
    if not current or current.id ~= target then
      focus_workspace(target)
    end
    wanted[target] = window.address
    hl.dispatch(hl.dsp.layout("front"))
  end
  hl.dispatch(hl.dsp.focus({ window = "address:" .. window.address }))
  if target then
    wanted[target] = nil
  end
end

-- What the key's command opens or focuses next teaches the key its app, unless it is another
-- key's; the lesson waits for the next window then. Another app key pressed ends it.
local pending = nil
local generation = 0

function M.expect(app)
  if app.pattern then
    pending = nil
    return
  end
  generation = generation + 1
  local mine = generation
  local before = {}
  for _, window in ipairs(hl.get_windows() or {}) do
    before[window.address] = true
  end
  local active = hl.get_active_window()
  pending = { app = app, before = before, active = active and active.address, focus = true, generation = mine }
  hl.timer(function()
    if pending and pending.generation == mine then
      pending.focus = false
    end
  end, { timeout = FOCUS_LEARN_MS, type = "oneshot" })
  hl.timer(function()
    if pending and pending.generation == mine then
      pending = nil
    end
  end, { timeout = LEARN_SECONDS * 1000, type = "oneshot" })
end

function M.learn_from_open(window)
  if pending and window and window.address and not pending.before[window.address] then
    if M.learn(pending.app, window.class) then
      pending = nil
    end
  end
end

function M.learn_from_focus(window)
  if not (pending and pending.focus and window and window.address) then
    return
  end
  if window.address ~= pending.active and pending.before[window.address] then
    if M.learn(pending.app, window.class) then
      pending = nil
    end
  end
end

function M.launch(app, new_window)
  -- The focus Primal moves on its way (to the Primal workspace) teaches no key.
  pending = nil
  local home = M.home_workspace()
  local current = hl.get_active_workspace()
  if home and current and home ~= current.id then
    focus_workspace(home)
  end
  M.expect(app)
  hl.exec_cmd(new_window and app.new_command or app.command)
end

function M.windows_of(app)
  local list = {}
  for _, window in ipairs(hl.get_windows() or {}) do
    if window.mapped ~= false and M.matches(app, window.class) then
      table.insert(list, window)
    end
  end
  return list
end

function M.go(app)
  pending = nil
  local active = hl.get_active_window()
  local window = M.choose(app, M.windows_of(app), active)
  if not window then
    return M.launch(app, false)
  end
  if active and window.address == active.address then
    return
  end
  M.show(window)
end

-- ---------------------------------------------------------------- binds

local function option_list(value, default)
  if value == nil then
    return default
  end
  if type(value) == "string" then
    return { value }
  end
  return type(value) == "table" and value or default
end

function M.configure(options)
  options = type(options) == "table" and options or {}
  M.app_mods, M.new_mods, M.skip = {}, {}, {}
  for _, chord in ipairs(option_list(options.app_keys, { "SUPER + SHIFT" })) do
    local mods = M.parse_mods(chord)
    if mods then
      M.app_mods[mods] = true
    end
  end
  for _, chord in ipairs(option_list(options.new_window_keys, {})) do
    local mods = M.parse_mods(chord)
    if mods then
      table.insert(M.new_mods, chord)
    end
  end
  for _, keys in ipairs(option_list(options.skip, {})) do
    local chord = M.parse_chord(keys)
    if chord then
      M.skip[chord.id] = true
    end
  end
end

M.configure(nil)

local LAYOUT_TOGGLE = "omarchy-hyprland-workspace-layout-toggle"

-- Super + L (and Super + Alt + L) cycle through Primal too.
function M.layout_toggle_command(command)
  if type(command) ~= "string" then
    return nil
  end
  local direction = command:match("^%s*" .. pattern_escape(LAYOUT_TOGGLE) .. "%s*(%a*)%s*$")
  if direction == nil then
    return nil
  end
  local tool = shell_quote(M.dir .. "/bin/primal") .. " layout"
  if direction == "back" then
    return tool .. " back || " .. LAYOUT_TOGGLE .. " back"
  end
  return tool .. " || " .. LAYOUT_TOGGLE
end

-- Wrap o.bind so the app keys bound from here on (Omarchy's and yours) go to their app.
function M.wrap(bind)
  return function(keys, description, dispatcher, options)
    local chord = M.parse_chord(keys)
    if chord and M.app_mods[chord.mods] and not M.skip[chord.id] then
      local command = M.launch_command(dispatcher, description)
      if command and M.is_app_command(command) then
        local app = M.register_app(chord, description, command)
        local function go()
          M.go(app)
        end
        if o.bind_commands then
          o.bind_commands[go] = command
        end
        bind(keys, description, go, options)

        for _, mods in ipairs(M.new_mods) do
          local new_keys = mods .. " + " .. chord.key
          local function new_window()
            M.launch(app, true)
          end
          if o.bind_commands then
            o.bind_commands[new_window] = app.new_command
          end
          hl.unbind(new_keys)
          bind(new_keys, (description or "App") .. " (new window)", new_window, options)
        end
        return
      end
    end
    if chord then
      M.apps[chord.id] = nil -- no app key any more, so it claims no app
    end

    local toggle = M.layout_toggle_command(dispatcher)
    if toggle then
      dispatcher = toggle
    end
    return bind(keys, description, dispatcher, options)
  end
end

-- ---------------------------------------------------------------- setup

function M.enabled()
  local file = io.open(M.paths.shell, "r")
  if not file then
    return false
  end
  local text = file:read("a") or ""
  file:close()
  return text:find('"' .. PLUGIN_ID .. '"', 1, true) ~= nil
end

-- Whether Primal is loaded, for the plugin's service and the bar: `primal mark` writes it only into a
-- private runtime folder of this user's ($XDG_RUNTIME_DIR), never into shared storage like /tmp.
local function write_marker(state)
  os.execute(shell_quote(M.dir .. "/bin/primal") .. " mark " .. state .. " >/dev/null 2>&1")
end

function M.reload_learned()
  M.learned = M.load_learned()
end

-- Omarchy saves each workspace's layout by name (o.workspace_mode) and its scripts and bar read
-- the name back as plain letters, so Primal is saved as "primal" and handed to Hyprland as its Lua
-- layout here. Without Primal loaded, "primal" is a layout Hyprland doesn't know, and the
-- workspace tiles.
function M.translate_rule(rule)
  if type(rule) == "table" and rule.layout == M.LAYOUT then
    local copy = {}
    for key, value in pairs(rule) do
      copy[key] = value
    end
    copy.layout = M.LAYOUT_NAME
    return copy
  end
  return rule
end

local function wrap_workspace_rule()
  local original = rawget(hl, "__primal_workspace_rule") or hl.workspace_rule
  hl.__primal_workspace_rule = original
  hl.workspace_rule = function(rule, ...)
    return original(M.translate_rule(rule), ...)
  end
end

local function unwrap_workspace_rule()
  local original = rawget(hl, "__primal_workspace_rule")
  if original then
    hl.workspace_rule = original
    hl.__primal_workspace_rule = nil
  end
end

function M.setup(options)
  if not M.enabled() then
    unwrap_workspace_rule()
    write_marker("off")
    return M
  end

  M.configure(options)
  M.reload_learned()

  hl.layout.register(M.LAYOUT, {
    recalculate = M.recalculate,
    layout_msg = M.layout_msg,
  })
  wrap_workspace_rule()
  hl.window_rule({ name = "primal-instant", match = { tag = M.TAG }, no_anim = true })

  hl.on("window.open", function(window)
    M.learn_from_open(window)
    if window and M.is_primal(window.workspace) then
      set_tag(window.address, true)
    end
  end)

  hl.on("window.active", function(window)
    if not window then
      return
    end
    M.learn_from_focus(window)
    local workspace = window.workspace
    if M.is_primal(workspace) then
      if not window.floating and front[workspace.id] ~= window.address then
        hl.dispatch(hl.dsp.layout("front"))
      end
    elseif has_tag(window, M.TAG) then
      M.sync_workspace(workspace)
    end
  end)

  -- A move is still landing when this fires; tag or untag once it has.
  hl.on("window.move_to_workspace", function(window)
    local address = window and window.address
    hl.timer(function()
      local moved = address and hl.get_window("address:" .. address)
      if moved and has_tag(moved, M.TAG) ~= M.is_primal(moved.workspace) then
        set_tag(address, not has_tag(moved, M.TAG))
      end
    end, { type = "oneshot", timeout = 1 })
  end)

  hl.on("workspace.active", function(workspace)
    if M.is_primal(workspace) and workspace.monitor then
      last_primal[workspace.monitor.name] = workspace.id
    end
    M.sync_workspace(workspace)
  end)

  hl.on("hyprland.start", M.sync)
  hl.on("config.reloaded", M.sync)

  o.bind = M.wrap(o.bind)
  o.primal = M
  write_marker("on")
  return M
end

require("default.hypr.helpers")

if type(hl) == "table" and hl.layout and not _G.primal_testing then
  M.setup(_G.primal_options)
end

return M
