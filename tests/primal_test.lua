-- Unit tests for hypr/primal.lua, run with plain Lua (5.4 or later), no Hyprland:
--   lua tests/primal_test.lua
-- A fake `hl` records what Primal binds and dispatches; nothing touches the desktop or your config.

local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
_G.primal_testing = true
package.preload["default.hypr.helpers"] = function() return true end

local dispatched, bound, unbound, timers = {}, {}, {}, {}
local windows, active, workspaces, active_ws = {}, nil, {}, nil
local on_dispatch = nil -- what Hyprland does as a dispatch lands (a focus event, say)

local function reset()
  dispatched, bound, unbound, timers = {}, {}, {}, {}
  windows, active, workspaces, active_ws = {}, nil, {}, nil
  on_dispatch = nil
end

local function describe(kind)
  return function(spec) return { kind = kind, spec = spec } end
end

_G.hl = {
  dsp = {
    focus = describe("focus"),
    layout = describe("layout"),
    window = { move = describe("move"), tag = describe("tag") },
    workspace = { toggle_special = describe("toggle_special") },
    exec_cmd = describe("exec"),
  },
  dispatch = function(d)
    table.insert(dispatched, d)
    if on_dispatch then on_dispatch(d) end
  end,
  exec_cmd = function(cmd) table.insert(dispatched, { kind = "exec", spec = cmd }) end,
  bind = function(keys, dispatcher) bound[keys] = dispatcher end,
  unbind = function(keys) table.insert(unbound, keys) bound[keys] = nil end,
  timer = function(fn) table.insert(timers, fn) end,
  get_windows = function() return windows end,
  get_active_window = function() return active end,
  get_workspaces = function() return workspaces end,
  get_active_workspace = function() return active_ws end,
  get_active_special_workspace = function() return nil end,
  get_workspace_windows = function() return {} end,
}

_G.o = { bind_commands = {} }
function o.bind(keys, description, dispatcher) bound[keys] = dispatcher end

local M = dofile(here .. "/../hypr/primal.lua")

local failures, count = 0, 0
local function test(name, fn)
  count = count + 1
  reset()
  M.learned, M.apps = {}, {}
  M.configure(nil)
  local ok, err = pcall(fn)
  if not ok then
    failures = failures + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

local function eq(actual, expected, what)
  if actual ~= expected then
    error((what or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function kinds()
  local list = {}
  for _, d in ipairs(dispatched) do
    table.insert(list, d.kind)
  end
  return table.concat(list, ",")
end

-- ------------------------------------------------------------- chords

test("parse_chord normalizes modifiers and keys", function()
  local chord = M.parse_chord("SUPER + SHIFT + k")
  eq(chord.mods, "SHIFT+SUPER", "mods")
  eq(chord.id, "SHIFT+SUPER+K", "id")
  eq(M.parse_chord("shift+super+K").id, "SHIFT+SUPER+K", "order and case")
  eq(M.parse_chord("CONTROL + ALT + Delete").id, "ALT+CTRL+DELETE", "aliases")
  eq(M.parse_chord("K"), nil, "a bare key is no chord")
  eq(M.parse_chord(42), nil, "not a string")
  eq(M.parse_mods("MOD3 + SHIFT"), "MOD3+SHIFT", "mods only")
end)

-- ------------------------------------------------------------- commands

test("launch_command covers Omarchy's bind forms", function()
  eq(M.launch_command("signal-desktop"), "signal-desktop")
  eq(M.launch_command({ omarchy = "browser" }), "omarchy-launch-browser")
  eq(M.launch_command({ launch = "omawrite" }), "uwsm-app -- omawrite")
  eq(M.launch_command({ launch = "obsidian", focus = "^obsidian$" }), "omarchy-launch-or-focus '^obsidian$' 'uwsm-app -- obsidian'")
  eq(M.launch_command({ webapp = "https://x.com/" }), "omarchy-launch-webapp 'https://x.com/'")
  eq(M.launch_command({ webapp = "https://photos.google.com/", focus = true }, "Google Photos"),
    "omarchy-launch-or-focus-webapp 'Google Photos' 'https://photos.google.com/'")
  eq(M.launch_command({ tui = "btop" }), "omarchy-launch-tui 'btop'")
  eq(M.launch_command({ menu = "theme" }), nil, "a menu is not a command")
  eq(M.launch_command({ ipc = "notifications.dismissAll" }), nil, "an ipc call is not a command")
  local fn = function() end
  o.bind_commands[fn] = "omarchy-launch-terminal"
  eq(M.launch_command(fn), "omarchy-launch-terminal", "a function bind with a command")
  eq(M.launch_command(function() end), nil, "a function bind without one")
end)

test("is_app_command leaves Omarchy's utilities alone", function()
  eq(M.is_app_command("omarchy-launch-browser"), true)
  eq(M.is_app_command("uwsm-app -- obsidian"), true)
  eq(M.is_app_command("'/home/u/.local/bin/obsidian' open"), true)
  eq(M.is_app_command("omacalc"), true)
  eq(M.is_app_command("omarchy-input-method cycle back"), false)
  eq(M.is_app_command("omarchy-toggle-bar"), false)
  eq(M.is_app_command("hyprctl dispatch 'x'"), false)
  eq(M.is_app_command(""), false)
end)

test("new_window_command drops the focus from launch-or-focus launchers", function()
  eq(M.new_window_command("omarchy-launch-or-focus-webapp 'Google Photos' 'https://photos.google.com/'"),
    "omarchy-launch-webapp 'https://photos.google.com/'")
  eq(M.new_window_command("omarchy-launch-or-focus-webapp 'chrome-web.whatsapp.com__-WABusiness' 'https://web.whatsapp.com/' --profile-directory=WABusiness"),
    "omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=WABusiness")
  eq(M.new_window_command("omarchy-launch-or-focus '^obsidian$' 'uwsm-app -- obsidian'"), "uwsm-app -- obsidian")
  eq(M.new_window_command("omarchy-launch-or-focus slack"), "uwsm-app -- slack")
  eq(M.new_window_command("omarchy-launch-or-focus-tui 'lazydocker'"), "omarchy-launch-tui 'lazydocker'")
  eq(M.new_window_command("omarchy-launch-browser --profile-directory=Default"), "omarchy-launch-browser --profile-directory=Default")
end)

test("webapp_class_pattern matches Chromium's app window classes", function()
  local function matches(command, class)
    local pattern = M.webapp_class_pattern(command)
    return pattern ~= nil and class:match(pattern) ~= nil
  end
  eq(matches("omarchy-launch-webapp 'https://app.slack.com/client'", "chrome-app.slack.com__client-Default"), true, "slack")
  eq(matches("omarchy-launch-or-focus-webapp 'x' 'https://mail.google.com/' --profile-directory=Default", "chrome-mail.google.com__-Default"), true, "gmail")
  eq(matches("omarchy-launch-webapp https://app.zoom.us/wc/home", "chrome-app.zoom.us__wc_home-Default"), true, "zoom")
  eq(matches("omarchy-launch-webapp 'https://chatgpt.com'", "chrome-chatgpt.com__-Default"), true, "no trailing slash")
  eq(matches("omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=WABusiness", "chrome-web.whatsapp.com__-WABusiness"), true, "a profile")
  eq(matches("omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=WABusiness", "chrome-web.whatsapp.com__-Default"), false, "another profile")
  eq(matches("omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=Default", "chrome-web.whatsapp.com__-WABusiness"), false, "the other way round")
  eq(matches("omarchy-launch-webapp 'https://x.com/'", "chrome-x.com__compose_post-Default"), false, "another page of the site")
  eq(matches("omarchy-launch-webapp 'https://x.com/'", "chromium"), false, "the browser")
  eq(M.webapp_class_pattern("omarchy-launch-browser"), nil, "not a web app")
end)

-- ------------------------------------------------------------- learning

test("learned classes round-trip through the state file", function()
  local path = os.tmpname()
  M.save_learned({ ["SHIFT+SUPER+K"] = { hash = "0000abcd", class = "Slack" }, ["MOD3+R"] = { hash = "00000001", class = "obsidian" } }, path)
  local learned = M.load_learned(path)
  os.remove(path)
  eq(learned["SHIFT+SUPER+K"].class, "Slack")
  eq(learned["MOD3+R"].hash, "00000001")
end)

test("a key forgets what it learned when its command changes", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + G"), "Signal", "omarchy-launch-signal")
  M.learned[app.id] = { hash = app.hash, class = "signal" }
  eq(M.matches(app, "signal"), true, "same command")
  local other = M.register_app(M.parse_chord("SUPER + SHIFT + G"), "WhatsApp", "uwsm-app -- whatsapp")
  eq(M.matches(other, "signal"), false, "rebound to another app")
end)

test("a key learns from the window its command opens", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + F"), "Files", "omarchy-launch-nautilus")
  windows = { { address = "0x1", class = "foot" } }
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(app)
  M.learn_from_open({ address = "0x1", class = "foot" })
  eq(M.learned_class(app), nil, "a window that was already there")
  M.learn_from_open({ address = "0x2", class = "org.gnome.Nautilus" })
  eq(M.learned_class(app), "org.gnome.Nautilus", "the new window")
  M.save_learned = saved
end)

test("a key learns from the window its command focuses", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Obsidian", "obsidian open")
  windows = { { address = "0x1", class = "foot" }, { address = "0x2", class = "obsidian" } }
  active = windows[1]
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(app)
  M.learn_from_focus({ address = "0x2", class = "obsidian" })
  eq(M.learned_class(app), "obsidian")
  M.save_learned = saved
end)

local CALENDAR = "omarchy-launch-webapp 'https://calendar.google.com/' --profile-directory=Default"
local CALENDAR_CLASS = "chrome-calendar.google.com__-Default"

-- An app that starts slowly: before its window comes, another key's web app opens (apps started at
-- login) or takes focus.
test("a key never learns a window another key's address claims", function()
  M.register_app(M.parse_chord("SUPER + SHIFT + C"), "Calendar", CALENDAR)
  local notes = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Notes", "'/home/u/.local/bin/notes' open")
  windows = { { address = "0x1", class = "foot" }, { address = "0x2", class = CALENDAR_CLASS } }
  active = windows[1]
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(notes)
  M.learn_from_open({ address = "0x3", class = CALENDAR_CLASS })
  eq(M.learned_class(notes), nil, "a calendar window that opens")
  M.learn_from_focus(windows[2])
  eq(M.learned_class(notes), nil, "the calendar taking focus")
  M.learn_from_open({ address = "0x4", class = "notes" })
  eq(M.learned_class(notes), "notes", "its own window, when it comes")
  M.save_learned = saved
end)

test("a key that learned another key's web app goes back to its own command", function()
  M.register_app(M.parse_chord("SUPER + SHIFT + C"), "Calendar", CALENDAR)
  local notes = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Notes", "'/home/u/.local/bin/notes' open")
  M.learned[notes.id] = { hash = notes.hash, class = CALENDAR_CLASS }
  local ws = { id = 11, tiled_layout = "dwindle", monitor = { name = "eDP-1" } }
  workspaces, active_ws = { ws }, ws
  windows = { { address = "0x2", class = CALENDAR_CLASS, workspace = ws, focus_history_id = 1 } }
  active = { address = "0x1", class = "foot", workspace = ws }
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.go(notes)
  eq(kinds(), "exec", "runs its command instead of going to the calendar")
  M.learn_from_open({ address = "0x4", class = "notes" })
  eq(M.learned_class(notes), "notes", "and learns again")
  M.save_learned = saved
end)

test("a key never learns a window another key learned", function()
  local obsidian = M.register_app(M.parse_chord("SUPER + SHIFT + O"), "Obsidian", "uwsm-app -- obsidian")
  M.learned[obsidian.id] = { hash = obsidian.hash, class = "obsidian" }
  local notes = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Notes", "'/home/u/.local/bin/notes' open")
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(notes)
  M.learn_from_open({ address = "0x3", class = "obsidian" })
  eq(M.learned_class(notes), nil, "notes")
  eq(M.learned_class(obsidian), "obsidian", "obsidian keeps it")
  M.save_learned = saved
end)

test("keys that run the same command share their app", function()
  local b = M.register_app(M.parse_chord("SUPER + SHIFT + B"), "Browser", "omarchy-launch-browser")
  local enter = M.register_app(M.parse_chord("SUPER + SHIFT + RETURN"), "Browser", "omarchy-launch-browser")
  M.learned[b.id] = { hash = b.hash, class = "chromium" }
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(enter)
  M.learn_from_open({ address = "0x2", class = "chromium" })
  eq(M.learned_class(enter), "chromium")
  M.save_learned = saved
end)

test("a key bound to something else no longer claims its app", function()
  local bind = M.wrap(o.bind)
  bind("SUPER + SHIFT + O", "Obsidian", "uwsm-app -- obsidian")
  M.learned["SHIFT+SUPER+O"] = { hash = M.apps["SHIFT+SUPER+O"].hash, class = "obsidian" }
  bind("SUPER + SHIFT + O", "Toggle bar", "omarchy-toggle-bar")
  local notes = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Notes", "obsidian open")
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(notes)
  M.learn_from_open({ address = "0x2", class = "obsidian" })
  eq(M.learned_class(notes), "obsidian")
  M.save_learned = saved
end)

test("pressing another app key ends the last key's lesson", function()
  local notes = M.register_app(M.parse_chord("SUPER + SHIFT + R"), "Notes", "'/home/u/.local/bin/notes' open")
  local files = M.register_app(M.parse_chord("SUPER + SHIFT + F"), "Files", "omarchy-launch-nautilus")
  local primal = { id = 11, tiled_layout = "lua:primal", monitor = { name = "eDP-1" } }
  local side = { id = 12, tiled_layout = "dwindle", monitor = { name = "eDP-1" } }
  local writer = { address = "0x2", class = "libreoffice-writer", workspace = primal }
  workspaces, active_ws = { primal, side }, side
  windows = { { address = "0x1", class = "foot", workspace = side }, writer }
  active = windows[1]
  local saved = M.save_learned
  M.save_learned = function() return true end
  M.expect(notes)
  -- Notes is still starting when Files is pressed: Primal goes to the Primal workspace to launch
  -- it, and Hyprland focuses the window in front there.
  on_dispatch = function(d)
    if d.kind == "focus" and d.spec.workspace then
      active = writer
      M.learn_from_focus(writer)
    end
  end
  M.go(files)
  eq(M.learned_class(notes), nil, "notes, Files launched")
  eq(M.learned_class(files), nil, "files")
  -- The same on the way to an app's window on the Primal workspace.
  local slack = M.register_app(M.parse_chord("SUPER + SHIFT + K"), "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  table.insert(windows, { address = "0x3", class = "chrome-app.slack.com__client-Default", workspace = primal })
  active, active_ws = windows[1], side
  M.expect(notes)
  M.go(slack)
  eq(M.learned_class(notes), nil, "notes, Slack shown")
  -- And on the way to a new window.
  active, active_ws = windows[1], side
  M.expect(notes)
  M.launch(slack, true)
  eq(M.learned_class(notes), nil, "notes, a new Slack window")
  M.save_learned = saved
end)

test("a web app never learns: its class comes from its address", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + K"), "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  M.expect(app)
  M.learn_from_open({ address = "0x9", class = "foot" })
  eq(M.learned[app.id], nil)
  eq(M.matches(app, "chrome-app.slack.com__client-Default"), true)
end)

test("a web app's key also has its site's other windows, unless another key is closer", function()
  local zoom = M.register_app(M.parse_chord("SUPER + SHIFT + Z"), "Zoom", "omarchy-launch-webapp 'https://app.zoom.us/wc/home'")
  eq(M.matches(zoom, "chrome-app.zoom.us__wc_home-Default"), true, "its own window")
  eq(M.matches(zoom, "chrome-app.zoom.us__wc_join_88372532792-Default"), true, "a call it opened")
  eq(M.matches(zoom, "chrome-zoom.us__-Default"), false, "another host")
  eq(M.matches(zoom, "chrome-xapp.zoom.us__-Default"), false, "a host ending the same")
  local x = M.register_app(M.parse_chord("SUPER + SHIFT + X"), "X", "omarchy-launch-webapp 'https://x.com/'")
  local post = M.register_app(M.parse_chord("SUPER + SHIFT + ALT + X"), "X Post", "omarchy-launch-webapp 'https://x.com/compose/post'")
  eq(M.matches(x, "chrome-x.com__-Default"), true, "x: its own")
  eq(M.matches(post, "chrome-x.com__-Default"), false, "post: x's window")
  eq(M.matches(post, "chrome-x.com__compose_post-Default"), true, "post: its own")
  eq(M.matches(x, "chrome-x.com__compose_post-Default"), false, "x: post's window")
  eq(M.matches(x, "chrome-x.com__i_status_1-Default"), true, "x: a tie goes to the general key")
  eq(M.matches(post, "chrome-x.com__compose_media-Default"), true, "post: closest by segment")
  local wa = M.register_app(M.parse_chord("SUPER + SHIFT + G"), "WhatsApp", "omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=Default")
  local wab = M.register_app(M.parse_chord("SUPER + SHIFT + D"), "WhatsApp Business", "omarchy-launch-webapp 'https://web.whatsapp.com/' --profile-directory=WABusiness")
  eq(M.matches(wa, "chrome-web.whatsapp.com__-WABusiness"), false, "profiles never mix")
  eq(M.matches(wab, "chrome-web.whatsapp.com__-WABusiness"), true, "the other profile")
  eq(M.matches(wab, "chrome-web.whatsapp.com__send-WABusiness"), true, "a page in that profile")
end)

-- ------------------------------------------------------------- choosing windows

test("choose picks the window used last, then steps through them", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + B"), "Browser", "omarchy-launch-browser")
  M.learned[app.id] = { hash = app.hash, class = "chromium" }
  local a = { address = "0x10", class = "chromium", focus_history_id = 3 }
  local b = { address = "0x20", class = "chromium", focus_history_id = 1 }
  local c = { address = "0x30", class = "chromium", focus_history_id = -1 }
  eq(M.choose(app, { a, b, c }, { address = "0x99", class = "foot" }), b, "most recent")
  eq(M.choose(app, { a, b, c }, b), c, "next after the active one")
  eq(M.choose(app, { a, b, c }, c), a, "wraps around")
  eq(M.choose(app, {}, nil), nil, "no window")
end)

test("pick puts the asked-for, then focused, then kept window in front", function()
  local t1 = { window = { address = "0x1", focus_history_id = 2 } }
  local t2 = { window = { address = "0x2", focus_history_id = 1, active = true } }
  local t3 = { window = { address = "0x3", focus_history_id = 0 } }
  eq(M.pick({ t1, t2, t3 }, "0x1", "0x3"), t1, "asked for")
  eq(M.pick({ t1, t2, t3 }, nil, "0x3"), t2, "focused")
  t2.window.active = false
  eq(M.pick({ t1, t2, t3 }, nil, "0x1"), t1, "kept")
  eq(M.pick({ t1, t2, t3 }, nil, "0xdead"), t3, "used last")
  eq(M.pick({ { index = 1 } }, nil, nil).index, 1, "a target without a window")
end)

test("recalculate fills the area with one window and parks the rest off screen", function()
  local placed = {}
  local function target(address, is_active)
    return { window = { address = address, active = is_active, tags = { "primal" }, workspace = { id = 5 } },
      place = function(self, box) placed[self.window.address] = box end }
  end
  local area = { x = 0, y = 32, w = 1728, h = 1085 }
  M.recalculate({ area = area, targets = { target("0x1", false), target("0x2", true), target("0x3", false) } })
  eq(placed["0x2"], area, "front fills the area")
  eq(placed["0x1"].y > area.y + area.h, true, "others below the screen")
  eq(placed["0x3"].w, area.w, "same size, so no resize when it comes in front")
  eq(#timers, 0, "tagged windows need no tag")
end)

-- ------------------------------------------------------------- binds

test("wrap turns an app key into go-to-app and adds the new-window key", function()
  M.configure({ new_window_keys = { "MOD3 + SHIFT" } })
  local bind = M.wrap(o.bind)
  bind("SUPER + SHIFT + K", "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  eq(type(bound["SUPER + SHIFT + K"]), "function", "app key")
  eq(type(bound["MOD3 + SHIFT + K"]), "function", "new-window key")
  eq(o.bind_commands[bound["SUPER + SHIFT + K"]], "omarchy-launch-webapp 'https://app.slack.com/client'", "menu command")
end)

test("wrap leaves other keys as they are", function()
  local bind = M.wrap(o.bind)
  bind("SUPER + SHIFT + I", "Switch input language back", "omarchy-input-method cycle back")
  eq(bound["SUPER + SHIFT + I"], "omarchy-input-method cycle back", "an Omarchy utility")
  bind("SUPER + SHIFT + ALT + B", "Browser (private)", { omarchy = "browser --private" })
  eq(type(bound["SUPER + SHIFT + ALT + B"]), "table", "another chord")
  bind("SUPER + RETURN", "Terminal", "omarchy-launch-terminal")
  eq(bound["SUPER + RETURN"], "omarchy-launch-terminal", "Super alone")
  M.configure({ skip = { "SUPER + SHIFT + Q" } })
  bind = M.wrap(o.bind)
  bind("SUPER + SHIFT + Q", "Calculator", "omacalc")
  eq(bound["SUPER + SHIFT + Q"], "omacalc", "a skipped key")
end)

test("wrap sends Super + L through Primal's cycle", function()
  local bind = M.wrap(o.bind)
  bind("SUPER + L", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
  bind("SUPER + ALT + L", "Cycle workspace layout back", "omarchy-hyprland-workspace-layout-toggle back")
  local forward, back = bound["SUPER + L"], bound["SUPER + ALT + L"]
  eq(forward:find("/bin/primal' layout || omarchy-hyprland-workspace-layout-toggle", 1, true) ~= nil, true, forward)
  eq(back:find("/bin/primal' layout back || omarchy-hyprland-workspace-layout-toggle back", 1, true) ~= nil, true, back)
end)

-- ------------------------------------------------------------- going to an app

test("go focuses the app's window; with none, launches it", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + K"), "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  local ws = { id = 11, tiled_layout = "dwindle", monitor = { name = "eDP-1" } }
  workspaces, active_ws = { ws }, ws
  windows = { { address = "0x5", class = "chrome-app.slack.com__client-Default", workspace = ws, focus_history_id = 2 } }
  active = { address = "0x6", class = "foot", workspace = ws }
  M.go(app)
  eq(kinds(), "focus", "focus only")
  eq(dispatched[1].spec.window, "address:0x5")
  dispatched, windows = {}, {}
  M.go(app)
  eq(kinds(), "exec", "launch")
end)

test("go on a Primal workspace puts the window in front before focusing it", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + K"), "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  local ws = { id = 11, tiled_layout = "lua:primal", monitor = { name = "eDP-1" } }
  workspaces, active_ws = { ws }, ws
  windows = { { address = "0x5", class = "chrome-app.slack.com__client-Default", workspace = ws } }
  M.go(app)
  eq(kinds(), "layout,focus")
end)

test("go brings a hidden window to the Primal workspace", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + K"), "Slack", "omarchy-launch-webapp 'https://app.slack.com/client'")
  local primal = { id = 11, tiled_layout = "lua:primal", monitor = { name = "eDP-1" } }
  local hidden = { id = -98, name = "special:stayin-alive", special = true }
  workspaces, active_ws = { primal }, primal
  windows = { { address = "0x5", class = "chrome-app.slack.com__client-Default", workspace = hidden } }
  M.go(app)
  eq(kinds(), "move,layout,focus")
  eq(dispatched[1].spec.workspace, "11")
end)

test("launching from another workspace goes to the Primal one first", function()
  local app = M.register_app(M.parse_chord("SUPER + SHIFT + F"), "Files", "omarchy-launch-nautilus")
  local primal = { id = 11, tiled_layout = "lua:primal", monitor = { name = "eDP-1" } }
  local side = { id = 12, tiled_layout = "dwindle", monitor = { name = "eDP-1" } }
  workspaces, active_ws = { primal, side }, side
  M.go(app)
  eq(kinds(), "focus,exec")
  eq(dispatched[1].spec.workspace, "11")
end)

test("Omarchy's saved name for Primal reaches Hyprland as the Lua layout", function()
  local rule = { workspace = "11", layout = "primal" }
  local translated = M.translate_rule(rule)
  eq(translated.layout, "lua:primal", "translated")
  eq(translated.workspace, "11", "the rest kept")
  eq(rule.layout, "primal", "the caller's table untouched")
  eq(M.translate_rule({ workspace = "12", layout = "scrolling" }).layout, "scrolling", "other layouts")
  eq(M.translate_rule({ workspace = "13", layout = "lua:primal" }).layout, "lua:primal", "0.1's name")
end)

print(string.format("%d tests, %d failed", count, failures))
os.exit(failures == 0 and 0 or 1)
