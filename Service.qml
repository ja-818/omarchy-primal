import QtQuick
import Quickshell

// Primal lives in Hyprland's Lua config (hypr/primal.lua, loaded from ~/.config/hypr/hyprland.lua),
// which reads whether this plugin is on as the config loads. This service keeps the two in step:
// when the plugin is turned on, and when it is turned off or removed, it has Hyprland reload, so
// Primal starts or stops without a logout. A shell restart or a plugin reload changes nothing.
// No daemon, no timers: one short command at start and one at stop.
Item {
  id: root

  // Injected by the shell's service loader.
  property var shell: null
  property var manifest: null

  readonly property string tool: String(Qt.resolvedUrl("bin/primal")).replace(/^file:\/\//, "")

  Component.onCompleted: Quickshell.execDetached(["bash", root.tool, "sync"])

  // Unloading is a reload, a shell restart, or the plugin being turned off or removed. The tool
  // waits a few seconds, then reloads Hyprland only if the plugin really is off.
  Component.onDestruction: Quickshell.execDetached(["bash", root.tool, "sync", "--later"])
}
