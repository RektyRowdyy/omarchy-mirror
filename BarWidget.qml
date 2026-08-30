import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Bar icon for the android-mirror CLI bundled in bin/. Polls `status` on a
// timer and reflects connection state through icon color; clicking drives
// the same three actions the CLI and the SUPER+SHIFT+R keybinding use.
BarWidget {
  id: root
  moduleName: "io.github.rektyrowdyy.android-mirror"

  // Resolve the bundled script's absolute path relative to this QML file, so
  // the widget works regardless of where the plugin folder was installed —
  // same idiom vitals uses for its collector.py.
  readonly property string binPath: Qt.resolvedUrl("bin/android-mirror").toString().replace(/^file:\/\//, "")

  readonly property int refreshIntervalSec: intSetting("refreshIntervalSec", 15, 5, 300)
  readonly property int screenFillPercent: intSetting("screenFillPercent", 92, 40, 100)
  readonly property bool turnScreenOff: setting("turnScreenOff", false) === true

  property var status: ({ state: "unknown", address: null })
  readonly property bool busy: statusProcess.running

  readonly property color activeColor: bar ? bar.barForeground : Color.foreground
  readonly property color dimColor: Qt.darker(activeColor, 1.55)
  readonly property color urgentColor: bar ? bar.urgent : Color.urgent
  readonly property color iconColor: {
    if (status.state === "wireless") return activeColor
    if (status.state === "usb") return urgentColor
    return dimColor
  }

  function intSetting(name, fallback, min, max) {
    var n = parseInt(String(setting(name, fallback)), 10)
    if (!isFinite(n)) n = fallback
    if (n < min) n = min
    if (n > max) n = max
    return n
  }

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function runAction(subcommand) {
    if (!root.bar) return
    var env = "ANDROID_MIRROR_FILL_PERCENT=" + root.screenFillPercent
      + " ANDROID_MIRROR_TURN_SCREEN_OFF=" + (root.turnScreenOff ? "1" : "0") + " "
    root.bar.run(env + Util.shellQuote(root.binPath) + " " + subcommand)
    // Optimistic: reflect the click immediately instead of waiting a full
    // refresh cycle for the timer to notice the state changed.
    refreshDelay.restart()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // Gives a launched/disconnected scrcpy or adb call a moment to land before
  // the next status poll, so the icon doesn't sit stale for a full interval.
  Timer {
    id: refreshDelay
    interval: 1500
    onTriggered: root.refresh()
  }

  Process {
    id: statusProcess
    running: false
    command: [root.binPath, "status"]
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
      onStreamFinished: root.status = Model.parseStatus(text)
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.status = { state: "offline", address: null }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    foreground: root.iconColor
    useActiveColor: false
    slotSize: Style.bar.iconSlot
    opticalSize: Style.bar.iconCanvas + 2
    fontSize: Style.bar.iconFont + 1
    tooltipText: Model.tooltipFor(root.status)

    onPressed: function(b) {
      if (b === Qt.RightButton) root.runAction("disconnect")
      else if (b === Qt.MiddleButton) root.refresh()
      else root.runAction("launch")
    }
  }
}
