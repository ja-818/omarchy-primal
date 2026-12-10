# Primal

One workspace, one app at a time. Press an app's key and that app fills the screen, alone: every
other window on the workspace gets out of the way, so nothing shows behind it, not even through a
see-through window. The key goes to the app's window you already have; it never opens a second
one unless you ask for it.

A plugin for **Omarchy** (Hyprland's Lua config and the Quattro shell). Primal is a layout for
Super + L, next to tiling, scrolling and floating, so you choose the workspaces it runs on.

Named for, and inspired by, the way [ThePrimeagen](https://www.youtube.com/@ThePrimeagen) says he
uses his computer: every app a keystroke away, full screen. Primal is not affiliated with or
endorsed by him.

<img src="preview.png" alt="A Primal workspace: the focused app fills the screen below the bar, the other apps wait off screen, each a key away" width="640">

## What it does

- **A layout.** On a Primal workspace the app you're on fills the screen below the bar (gaps and
  bar as your desktop has them). The other windows there wait off screen, at the same size, so
  bringing one back is instant and nothing gets resized. Opening and closing work as usual: a new
  window comes in front, and closing one brings back the app you used before it.
- **App keys go to the app.** Every key on Omarchy's app chord (Super + Shift + a key) that
  launches something goes to that app's window instead: the one you used last, wherever it is.
  Pressed again on the app, it steps through the app's windows. Only an app with no window is
  launched.
- **Apps live on the Primal workspace.** A window coming out of hiding (a kept app in
  [Stayin' Alive](https://github.com/ja-818/omarchy-stayin-alive), the scratchpad, the dock) comes
  to your Primal workspace, and an app the key has to launch opens there.
- **A new window when you want one.** Optionally, another chord opens a new window of the app:
  Shift + Caps + key, say, if Caps Lock is where your app keys live.
- **Side by side stays possible.** Primal only runs on the workspaces you give it. Move a window
  to another workspace (Super + Shift + 2) to work with it next to something else; its app key
  takes you there.
- **Instant.** Windows on a Primal workspace switch without animation; elsewhere Omarchy's
  animations are untouched.
- **In the bar.** Omarchy's workspace numbers draw the layout of the workspace you're on as a
  shape: a square tiles, a circle scrolls, a triangle floats, and a diamond is Primal. Clicking it
  cycles through all four, as Super + L does.

## Install

```bash
omarchy plugin add https://github.com/ja-818/omarchy-primal --enable
```

Primal runs inside Hyprland, so it needs two lines in `~/.config/hypr/hyprland.lua`. Put them
**before** `require("default.hypr.omarchy")`, so Primal sees Omarchy's app keys as they're bound:

```lua
-- Primal (ja818.primal): one workspace, one app at a time. Does nothing if the plugin is gone.
local primal = os.getenv("HOME") .. "/.config/omarchy/plugins/ja818.primal/hypr/primal.lua"
local found = io.open(primal); if found then found:close(); dofile(primal) end
```

Then `hyprctl reload && hyprctl configerrors`. The plugin never edits your Hyprland config itself.

Turning the plugin on also puts its workspaces widget in the bar, in the place of Omarchy's
(*Workspaces (Primal)*: the same widget, knowing Primal). Turning it off or removing it puts
Omarchy's back.

To give a workspace to Primal, press **Super + L** until the notification says *Primal* (it comes
after floating), or **Super + Alt + L** once from tiling. It stays Primal across logins, as
Omarchy's own layouts do.

### Update

```bash
omarchy plugin update ja818.primal
omarchy restart shell   # the shell loads a new version of the bar widget only as it starts
```

### Options

Set `primal_options` above those two lines to change the defaults:

```lua
primal_options = {
  app_keys = { "SUPER + SHIFT" },         -- chords whose launch keys go to their app (the default)
  new_window_keys = { "SUPER + CTRL + ALT + SHIFT" }, -- chords that open a new window (none by default)
  skip = { "SUPER + SHIFT + Q" },         -- app keys to leave as they are
}
```

A chord in `new_window_keys` takes its key from each app key: with the line above,
Super + Ctrl + Alt + Shift + K opens a new Slack window. Pick a chord nothing else uses: Omarchy
binds some Super + Shift + Ctrl and Super + Shift + Alt keys, and none on all four.

#### Shift + Caps for a new window

Which chord to use depends on what makes Caps Lock your app key:

- **[keyd](https://github.com/rvaiya/keyd)**, with held Caps as Super + Shift: have Shift + Caps +
  key send all four modifiers, and use `"SUPER + CTRL + ALT + SHIFT"` as above. In
  `/etc/keyd/default.conf`:

  ```ini
  [main]
  # Hold Caps: Super + Shift. Tap it: Caps Lock.
  capslock = overload(hyper, capslock)

  [hyper:M-S]

  [hyper+shift]
  a = C-A-M-S-a
  b = C-A-M-S-b
  # ...one line for each key you want, up to z
  enter = C-A-M-S-enter
  slash = C-A-M-S-slash
  ```

- **XKB**, with `kb_options = "caps:hyper"` in `~/.config/hypr/input.lua`: Caps Lock is `MOD3`, so
  use `new_window_keys = { "MOD3 + SHIFT" }`.

## How a key knows its app

- **Web apps** (Omarchy's *Web Apps*, `omarchy-launch-webapp`): read from the key's address and
  browser profile, the way Chromium names their windows, so two profiles never mix. The windows a
  web app opens at other addresses of its site (a Zoom call, a Slack huddle) are the key's too; when
  two keys share a site (X and X Post), each window goes to the key with the closest address.
- **Everything else**: learned. The first time a key launches its app, the window that opens (or
  the one its command focuses) is the key's app from then on. Rebind the key to something else and
  it learns again.
- **Never another key's app.** A key doesn't learn a window that belongs to another key (a web
  app's, or one another key learned), so an app that starts slowly isn't mistaken for whatever
  opens or takes focus first, like the apps that start with you at login; the key waits for its
  own window. A key that learned a web app's window before Primal checked for this runs its
  command again and learns its own. Keys that run the same command share their app.
- **Not app keys**: Omarchy's own utilities on the chord (`omarchy-toggle-*`, the input method,
  menus, `hyprctl` calls) are left as they are, as are keys with other modifiers
  (Super + Shift + Alt + B still opens a private window).

`primal keys` lists what each key learned; `primal forget "SUPER + SHIFT + K"` (or `primal forget`
for all) makes keys learn again.

## Command line

The tool lives inside the plugin and need not be on your `PATH`:

```bash
primal=~/.config/omarchy/plugins/ja818.primal/bin/primal

"$primal" layout          # Super + L: tiling, scrolling, floating, Primal
"$primal" layout back     # Super + Alt + L
"$primal" on [workspace]  # make a workspace Primal (the focused one by default)
"$primal" off [workspace] # back to Omarchy's default layout; with no workspace, every Primal one
"$primal" keys            # what each app key learned
"$primal" forget [key]    # forget it
"$primal" status          # JSON
```

## How it works

- `hypr/primal.lua` registers a Hyprland Lua layout, `lua:primal`. It puts one window in the
  workspace's area and the others below the monitor, where Hyprland draws nothing (a tiled window
  is drawn only on its own workspace's monitor).
- The window in front is the focused one. Focus changing inside the workspace (a key, a
  notification, Alt + Tab) brings the new one in front.
- Windows on a Primal workspace carry the `primal` tag, and a window rule turns off their
  animations; the tag comes off when a window leaves.
- The same file wraps Omarchy's `o.bind` while the config loads: app keys become "go to the app",
  and Super + L / Super + Alt + L run Primal's cycle (which hands the steps between Omarchy's own
  layouts to Omarchy's toggle).
- Files: learned keys in `~/.local/state/primal/apps`; Primal workspaces in Omarchy's own
  `~/.local/state/omarchy/workspace-layouts/`; whether Primal is loaded in
  `$XDG_RUNTIME_DIR/primal/loaded`, written only into a private runtime folder of yours, never into
  shared storage like /tmp. No network access, no root, no daemon.
- The plugin's service only keeps Hyprland in step with the plugin: turning the plugin on or off
  reloads Hyprland, which loads Primal or leaves it out.
- The bar widget is Omarchy's own: it reads Omarchy's `Workspaces.qml` as installed, adds the
  diamond and Primal's cycle to it, and creates it, so everything else follows Omarchy's updates.
  The manifest marks it a stand-in for `omarchy.workspaces` (`clonedFrom`), which is how the bar
  swaps one for the other.

## Limits

- Should an Omarchy update change the two lines of its workspaces widget that Primal edits, the
  bar shows Omarchy's widget unchanged (no diamond, Omarchy's cycle) until Primal catches up.
  Super + L keeps working either way.
- Tested on one monitor. Off-screen windows wait below their monitor; Hyprland should never draw
  them on another, but multi-monitor setups haven't been tried yet.

## Remove

1. Give Primal workspaces back to your default layout: `~/.config/omarchy/plugins/ja818.primal/bin/primal off`.
   (Skip it and they tile anyway once Primal is gone; Super + L works from there.)
2. Take the Primal lines (and any `primal_options`) out of `~/.config/hypr/hyprland.lua`, then
   `hyprctl reload && hyprctl configerrors`. Left in, they do nothing once the plugin is removed.
3. Remove the plugin:

   ```bash
   omarchy plugin remove ja818.primal
   ```

   The bar gets Omarchy's workspaces widget back.

4. Optionally delete what keys learned: `rm -r ~/.local/state/primal`.

Turning the plugin off (`omarchy plugin disable ja818.primal`) turns Primal off too: Hyprland
reloads, Primal workspaces tile, app keys do what they did before, and the bar has Omarchy's
workspaces widget again. Turning it back on brings it all back.

## Requirements

- Omarchy with Hyprland's Lua config (Hyprland 0.57 or later) and the Quickshell-based shell.
- `jq`, which Omarchy installs.

## Development

```bash
lua tests/primal_test.lua   # the Hyprland side, against a fake Hyprland
bash tests/cli_test.sh      # the command line: layout cycle, key names, sync (in a sandbox)
omarchy plugin validate .
tools/render-preview        # redraw preview.png
```

## License

MIT. See [LICENSE](LICENSE).
