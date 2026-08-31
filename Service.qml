import QtQuick
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

// Owns everything that talks to bin/android-mirror: polling (status,
// devices, config), the resulting state, and the mutating actions (mirror,
// disconnect, config writes). Panel.qml binds to this declaratively and
// otherwise only holds layout/keyboard-nav state — the same Service.qml
// split used by plugins/panels/tailscale and plugins/panels/dropbox in the
// shell itself.
Item {
  id: root

  property QtObject bar: null
  property var settings: ({})
  // Bound from Panel.qml's `opened`. Device polling (avahi-browse + adb
  // devices -l + a pgrep) is the more expensive of the two CLI calls, so it
  // only runs while the popup is actually visible; status polling (for the
  // bar icon) always runs regardless.
  property bool panelOpen: false

  readonly property string binPath: Model.stripFileUrl(Qt.resolvedUrl("bin/android-mirror"))
  readonly property int refreshIntervalSec: intSetting("refreshIntervalSec", 15, 5, 300)

  property var status: ({ state: "unknown", address: null })
  property var devices: []
  property var usbSerials: []
  readonly property bool anyConnected: status.state === "wireless" || status.state === "usb"
  readonly property bool busy: statusProcess.running || devicesProcess.running
  readonly property bool anyMirroring: devices.some(function(d) { return d.mirroring })
  property string lastError: ""

  // Mutable — reassigned wholesale each time `config get` returns (see
  // configProcess below), never patched field-by-field.
  property var configState: ({ screenFillPercent: 92, turnScreenOff: false })

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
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
    if (panelOpen && !devicesProcess.running) devicesProcess.running = true
  }

  // Lightweight poll for just the bar icon's status badge — used by the
  // periodic Timer below so the (expensive) device discovery scan stays
  // manual-only rather than re-running on every tick.
  function refreshStatus() {
    if (!statusProcess.running) statusProcess.running = true
  }

  // --- actions ---------------------------------------------------------

  function runAction(subcommand, target) {
    if (!root.bar) return
    var args = target ? (subcommand + " " + Util.shellQuote(target)) : subcommand
    root.bar.run(Util.shellQuote(root.binPath) + " " + args)
    root.lastError = ""
    refreshDelay.restart()
  }

  function mirror(target) {
    runAction("launch", target)
  }

  function disconnectDevice(target) {
    runAction("disconnect", target)
  }

  function setConfig(key, value) {
    if (!root.bar) return
    // Apply locally first: the CLI round-trip (bar.run's detached shell,
    // then configRefreshDelay's re-fetch) takes long enough that bound
    // controls — PanelSlider in particular, which snaps back to `value` the
    // instant it's released — would visibly revert to the stale value and
    // then jump forward once the re-fetch lands. Writing configState here
    // makes that jump synchronous with the click/release instead.
    root.configState = {
      screenFillPercent: key === "screenFillPercent" ? value : root.configState.screenFillPercent,
      turnScreenOff: key === "turnScreenOff" ? value : root.configState.turnScreenOff
    }
    root.bar.run(Util.shellQuote(root.binPath) + " config set " + key + " " + Util.shellQuote(String(value)))
    configRefreshDelay.restart()
  }

  // --- polling -----------------------------------------------------------

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    onTriggered: root.refreshStatus()
  }

  // Gives a launched/disconnected/config-changed action a moment to land
  // before the next poll, so the panel doesn't sit stale.
  Timer {
    id: refreshDelay
    interval: 1200
    onTriggered: root.refresh()
  }

  Timer {
    id: configRefreshDelay
    interval: 300
    onTriggered: if (!configProcess.running) configProcess.running = true
  }

  Process {
    id: statusProcess
    running: false
    command: [root.binPath, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.status = Model.parseStatus(text)
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.status = { state: "offline", address: null }
    }
  }

  Process {
    id: devicesProcess
    running: false
    command: [root.binPath, "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseDevices(text)
        root.devices = parsed.devices
        root.usbSerials = parsed.usbSerials
      }
    }
    // Without this, a missing/broken bin/android-mirror (or a missing
    // dependency like jq) parses as an empty device list — Model.parseDevices
    // never throws — and the panel shows "No devices found: enable Wireless
    // debugging on your phone", which sends the user down the wrong path
    // entirely for what's actually a broken install.
    onExited: function(exitCode) {
      root.lastError = exitCode !== 0
        ? "Couldn't list devices (exit " + exitCode + ") — check that bin/android-mirror runs and its dependencies (jq, adb) are installed."
        : ""
    }
  }

  Process {
    id: configProcess
    running: false
    command: [root.binPath, "config", "get"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var obj = JSON.parse(text)
          if (obj && typeof obj === "object") {
            root.configState = {
              screenFillPercent: typeof obj.screenFillPercent === "number" ? obj.screenFillPercent : root.configState.screenFillPercent,
              turnScreenOff: typeof obj.turnScreenOff === "boolean" ? obj.turnScreenOff : root.configState.turnScreenOff
            }
          }
        } catch (e) {
          // keep the previous configState
        }
      }
    }
    // Same reasoning as devicesProcess: without this, a broken install just
    // silently keeps the last-known (or default) configState forever, with
    // no indication that OPTIONS is out of sync with what's actually on disk.
    onExited: function(exitCode) {
      root.lastError = exitCode !== 0
        ? "Couldn't read settings (exit " + exitCode + ") — check that bin/android-mirror runs and its dependencies (jq) are installed."
        : ""
    }
  }

  Component.onCompleted: configProcess.running = true
}
