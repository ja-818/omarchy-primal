import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Omarchy's workspaces widget, knowing one more layout. On the workspace a monitor shows, the
// widget draws that workspace's layout as a shape: a square tiles, a circle scrolls, a triangle
// floats, and a diamond is Primal. Clicking the shape cycles through all four, as Super + L does.
//
// It is Omarchy's own widget: this reads Omarchy's Workspaces.qml as it is installed, adds the
// diamond and Primal's cycle, and creates it here, so everything else follows Omarchy's updates.
// Should Omarchy change the lines these two edits hook into, the widget is Omarchy's unchanged
// (no diamond, Omarchy's cycle) rather than missing from the bar.
//
// The manifest declares this a stand-in for omarchy.workspaces: turning Primal on puts it in that
// widget's place in the bar, and turning Primal off or removing it puts Omarchy's back.
BarWidget {
  id: primal

  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string sourcePath: omarchyPath + "/shell/plugins/bar/widgets/Workspaces.qml"
  readonly property string primalTool: String(Qt.resolvedUrl("bin/primal")).replace(/^file:\/\//, "")
  readonly property string primalGlyph: String.fromCodePoint(0xF070B) // md-rhombus, beside md-square_rounded, -circle, -triangle

  property Item inner: null

  implicitWidth: inner ? inner.implicitWidth : 0
  implicitHeight: inner ? inner.implicitHeight : 0

  // Text edits on Omarchy's widget. Each is applied only where its hook is found.
  function patched(source) {
    var text = String(source || "")
    var glyph = /function modeGlyph\(mode\)\s*\{/
    if (glyph.test(text)) {
      text = text.replace(glyph, function(found) {
        return found + "\n    if (mode === \"primal\") return " + JSON.stringify(primal.primalGlyph)
      })
    }
    var toggle = "var command = \"omarchy-hyprland-workspace-layout-toggle\""
    if (text.indexOf(toggle) !== -1) {
      let cycle = Util.shellQuote(primal.primalTool) + " layout || omarchy-hyprland-workspace-layout-toggle"
      text = text.replace(toggle, "var command = " + JSON.stringify(cycle))
    }
    return text
  }

  function create(source) {
    var url = "file://" + primal.sourcePath
    try {
      return Qt.createQmlObject(primal.patched(source), primal, url)
    } catch (error) {
      console.warn("ja818.primal: Omarchy's workspaces widget didn't take Primal's edits, using it as it is: " + error)
    }
    try {
      return Qt.createQmlObject(String(source || ""), primal, url)
    } catch (error) {
      console.warn("ja818.primal: couldn't load Omarchy's workspaces widget: " + error)
    }
    return null
  }

  function build(source) {
    if (primal.inner) return
    var widget = primal.create(source)
    if (!widget) return
    widget.anchors.fill = primal
    // What the bar hands this widget goes on to Omarchy's, which then finds its peers on the
    // other monitors under this widget's name.
    widget.fixedEdge = Qt.binding(function() { return primal.fixedEdge })
    widget.bar = Qt.binding(function() { return primal.bar })
    widget.moduleName = Qt.binding(function() { return primal.moduleName })
    widget.settings = Qt.binding(function() { return primal.settings })
    primal.inner = widget
  }

  // Omarchy's widget relays "refresh" to every bar's copy by calling it on this one.
  function refresh() {
    if (primal.inner && typeof primal.inner.refresh === "function") primal.inner.refresh()
  }

  FileView {
    path: primal.sourcePath
    blockLoading: true
    printErrors: false
    onLoaded: primal.build(text())
  }
}
