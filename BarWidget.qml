import QtQuick
import qs.Commons
import qs.plugins.bar.widgets as OmarchyBar

// Omarchy's workspaces widget, live from Omarchy itself, knowing one more layout. On the workspace
// a monitor shows, the widget draws that workspace's layout as a shape: a square tiles, a circle
// scrolls, a triangle floats, and a diamond is Primal. Clicking the shape cycles through all four,
// as Super + L does. Everything else is Omarchy's own and follows Omarchy's updates.
//
// The manifest declares this widget a stand-in for omarchy.workspaces: turning Primal on puts it
// in that widget's place in the bar, and turning Primal off or removing it puts Omarchy's back.
OmarchyBar.Workspaces {
  id: primal

  readonly property string primalTool: String(Qt.resolvedUrl("bin/primal")).replace(/^file:\/\//, "")

  function modeGlyph(mode) {
    if (mode === "primal") return String.fromCodePoint(0xF070B) // md-rhombus
    if (mode === "scrolling") return "󰝥"
    if (mode === "floating") return "󰔶"
    return "󱓻"
  }

  // The layout commands act on the focused workspace, so a click on another monitor's bar
  // focuses that monitor first. Primal's cycle hands the steps between Omarchy's own layouts to
  // Omarchy's toggle, and falls back to it if Primal's tool is missing.
  function cycleLayout() {
    if (!primal.bar) return
    var command = Util.shellQuote(primal.primalTool) + " layout || omarchy-hyprland-workspace-layout-toggle"
    if (primal.monitor && !primal.monitor.focused) {
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + primal.monitorName + "\" })") + " >/dev/null && " + command
    }
    primal.bar.run(command)
  }
}
