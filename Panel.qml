import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Popup content for the android-mirror bar widget, styled after
// crmne.hyprmoncfg's compact popover: a KeyboardPanel anchored under the bar
// icon, a hero row, a device list, and an options section. Loaded by
// BarWidget.qml's Loader, which also injects `bar`, `settings`, and
// `anchorItem` (see injectPanel() there).
Panel {
  id: root
  moduleName: "io.github.rektyrowdyy.android-mirror"
  ipcTarget: "io.github.rektyrowdyy.android-mirror"
  // manageIpc left at its default (true): the base Panel's own open/close/
  // toggle IPC handler is all this popup needs — no custom IPC methods like
  // bluetooth's toggleBluetooth, so there's nothing to hand-roll here.

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property string binPath: Qt.resolvedUrl("bin/android-mirror").toString().replace(/^file:\/\//, "")
  readonly property int refreshIntervalSec: intSetting("refreshIntervalSec", 15, 5, 300)

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Accent is reserved for "actively mirroring" — matches the mirroring
  // highlight already used per-device in DeviceRow — so a merely
  // connected-but-idle device doesn't look identical to one being mirrored.
  readonly property color heroBadgeColor: {
    if (anyMirroring) return Color.accent
    if (status.state === "wireless") return root.foreground
    if (status.state === "usb") return root.urgent
    return root.dim
  }

  property var status: ({ state: "unknown", address: null })
  property var devices: []
  property var usbSerials: []
  readonly property bool anyConnected: status.state === "wireless" || status.state === "usb"
  readonly property bool busy: statusProcess.running || devicesProcess.running
  // turnScreenOff is only read when scrcpy starts (bin/android-mirror
  // cmd_launch), so flipping it mid-session can't affect an already-open
  // mirror window — disable the toggle while any device is mirroring rather
  // than let it look like it did something.
  readonly property bool anyMirroring: devices.some(function(d) { return d.mirroring })
  property string lastError: ""

  // Single reveal switch for the whole panel — every masked value (address,
  // port, serial) shows or hides together, same granularity as the eye
  // toggle in qs-bitwarden-cli.
  property bool revealed: false

  property int cursorIndex: 0
  property bool cursorActive: false

  function intSetting(name, fallback, min, max) {
    var n = parseInt(String(setting(name, fallback)), 10)
    if (!isFinite(n)) n = fallback
    if (n < min) n = min
    if (n > max) n = max
    return n
  }

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
    if (opened && !devicesProcess.running) devicesProcess.running = true
  }

  function openFromHotkey() {
    open()
  }

  onOpenedChanged: if (opened) refresh()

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

  // --- keyboard navigation ----------------------------------------------

  function rowCount() {
    return root.devices.length
  }

  function moveCursor(dy) {
    var count = rowCount()
    if (count === 0) return
    root.cursorActive = true
    root.cursorIndex = ((root.cursorIndex + dy) % count + count) % count
  }

  function activateCursor() {
    var count = rowCount()
    if (count === 0 || root.cursorIndex >= count) return
    root.mirror(root.devices[root.cursorIndex].id)
  }

  // --- state polling -----------------------------------------------------

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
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
      id: statusStdout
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
      id: devicesStdout
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseDevices(text)
        root.devices = parsed.devices
        root.usbSerials = parsed.usbSerials
        if (root.cursorIndex >= root.devices.length) root.cursorIndex = Math.max(0, root.devices.length - 1)
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(14)

        // --- hero row ------------------------------------------------

        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, eyeButton.implicitHeight)

          Item {
            id: heroIcon
            implicitWidth: heroGlyph.implicitWidth
            implicitHeight: heroGlyph.implicitHeight
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            opacity: root.anyConnected ? 1.0 : 0.6

            Text {
              id: heroGlyph
              text: ""
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }

            Text {
              anchors.right: heroGlyph.right
              anchors.bottom: heroGlyph.bottom
              anchors.rightMargin: -Style.space(2)
              anchors.bottomMargin: -Style.space(1)
              text: Model.statusBadgeGlyph(root.status.state, root.anyMirroring)
              color: root.heroBadgeColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: eyeButton.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              width: parent.width
              text: "Omarchy Mirror"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              text: {
                if (root.status.state === "wireless") return "Connected wirelessly"
                if (root.status.state === "usb") return "USB only"
                if (root.status.state === "offline") return "No device connected"
                return "Checking…"
              }
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              elide: Text.ElideRight
            }
          }

          Button {
            id: eyeButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: root.revealed ? "󰈉" : "󰈈"
            tooltipText: root.revealed ? "Hide address & serial" : "Show address & serial"
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            onClicked: root.revealed = !root.revealed
          }
        }

        Text {
          visible: root.lastError !== ""
          width: parent.width
          text: root.lastError
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        PanelSeparator { foreground: root.foreground }

        // --- devices ---------------------------------------------------

        PanelSectionHeader {
          text: "DEVICES"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: root.devices.length > 0

          Repeater {
            model: root.devices

            DeviceRow {
              width: column.width
              rowIndex: index
              device: modelData
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.devices.length === 0

          ActionRow {
            icon: root.busy ? "󰑐" : "󰍉"
            title: root.busy ? "Searching…" : "No devices found"
            subtitle: "Enable Wireless debugging on your phone, then rescan"
            onActivated: root.refresh()
          }

          ActionRow {
            visible: root.usbSerials.length > 0
            icon: "󰕓"
            title: "Bootstrap over USB"
            subtitle: root.usbSerials.length + " device(s) attached over USB"
            onActivated: root.mirror(root.usbSerials[0])
          }
        }

        PanelSeparator { foreground: root.foreground }

        // --- options -----------------------------------------------------

        PanelSectionHeader {
          text: "OPTIONS"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Toggle {
          width: parent.width
          enabled: !root.anyMirroring
          opacity: enabled ? 1.0 : 0.55
          label: "Turn screen off"
          description: "While mirroring"
          checked: configState.turnScreenOff
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.setConfig("turnScreenOff", !configState.turnScreenOff)
        }

        Column {
          width: parent.width
          spacing: Style.space(6)
          // Like turnScreenOff, screenFillPercent only feeds compute_max_size
          // at scrcpy launch (bin/android-mirror cmd_launch) — dragging it
          // while a device is already mirroring can't resize that window.
          enabled: !root.anyMirroring
          opacity: enabled ? 1.0 : 0.55

          Text {
            text: "Window height: " + configState.screenFillPercent + "% of screen"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          PanelSlider {
            width: parent.width
            bar: root.bar
            integer: true
            minimum: 40
            maximum: 100
            value: configState.screenFillPercent
            onReleased: function(v) { root.setConfig("screenFillPercent", Math.round(v)) }
          }
        }

        // Shared hint for both options above — both only take effect on the
        // next mirror launch, so state it once rather than duplicating it
        // under the toggle and under the slider.
        Text {
          visible: root.anyMirroring
          width: parent.width
          text: "Disconnect to change options — they apply on the next mirror launch"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        Column {
          id: revealDetails
          width: parent.width
          spacing: Style.space(14)
          visible: root.revealed && root.devices.length > 0

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: "DETAILS"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: Style.space(4)

            InfoRow {
              label: "Address"
              value: {
                var d = root.selectedDeviceForDetail()
                if (!d || !d.address) return "—"
                return d.port ? (d.address + ":" + d.port) : d.address
              }
            }
            InfoRow { label: "Serial"; value: (root.selectedDeviceForDetail() && root.selectedDeviceForDetail().serial) || "—" }
            InfoRow { label: "Host"; value: (root.selectedDeviceForDetail() && root.selectedDeviceForDetail().host) || "—" }
          }
        }
      }
    }
  }

  // The device the reveal-detail block describes: the connected one if any,
  // else the first row. Kept as a function (not a property) since it's only
  // evaluated while the reveal block is visible.
  function selectedDeviceForDetail() {
    for (var i = 0; i < root.devices.length; i++) {
      if (root.devices[i].connected) return root.devices[i]
    }
    return root.devices.length > 0 ? root.devices[0] : null
  }

  component InfoRow: Item {
    id: infoRow
    property string label: ""
    property string value: ""

    width: parent ? parent.width : 0
    implicitHeight: Math.max(infoLabel.implicitHeight, infoValue.implicitHeight)

    Text {
      id: infoLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(parent.width * 0.34, Style.space(90))
      text: infoRow.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      id: infoValue
      anchors.left: infoLabel.right
      anchors.leftMargin: Style.space(8)
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: infoRow.value
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }

  component ActionRow: CursorSurface {
    id: actionRow
    property string icon: ""
    property string title: ""
    property string subtitle: ""
    signal activated()

    foreground: root.foreground
    implicitHeight: actionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: parent.hasCursor = true
      onExited: parent.hasCursor = false
      onClicked: actionRow.activated()
    }

    Row {
      id: actionContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(12)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: actionRow.icon
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
      }

      Column {
        width: parent.width - parent.children[0].width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Text {
          width: parent.width
          text: actionRow.title
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          visible: actionRow.subtitle !== ""
          width: parent.width
          text: actionRow.subtitle
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }
      }
    }
  }

  component DeviceRow: CursorSurface {
    id: row
    // Deliberately plain, not `required`: marking these `required` on an
    // inline `component X: Base { ... }` type instantiated by a Repeater's
    // explicit delegate bindings (`rowIndex: index; device: modelData`)
    // silently breaks construction here — the item mounts with zero size
    // and never paints, with no error beyond a one-time "device is
    // undefined" warning at scene startup. Confirmed by direct A/B test.
    property int rowIndex: 0
    property var device: null

    readonly property bool rowSelected: root.cursorActive && root.cursorIndex === rowIndex
    readonly property bool showActionButton: mouseArea.containsMouse || rowSelected

    hasCursor: rowSelected
    current: device.connected
    foreground: root.foreground
    fill: bar ? Style.hoverFillFor(bar.foreground, Color.accent) : "transparent"
    currentFill: bar ? Style.selectedFillFor(bar.foreground, Color.accent) : "transparent"

    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor

      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.cursorIndex = row.rowIndex
      }

      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton && row.device.connected) {
          root.disconnectDevice(row.device.id)
        } else {
          root.mirror(row.device.id)
        }
      }
    }

    Item {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight, actionButtons.implicitHeight)

      Text {
        id: deviceIcon
        text: row.device.transport === "usb" ? "󰕓" : "󰖩"
        color: row.device.mirroring ? Color.accent : (row.device.connected ? root.foreground : root.dim)
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Column {
        id: info
        spacing: Style.space(1)
        anchors.left: deviceIcon.right
        anchors.leftMargin: Style.space(10)
        anchors.right: actionButtons.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          width: parent.width
          text: row.device.name || row.device.id
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: row.device.mirroring
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          text: Model.subtitleFor(row.device)
          color: row.device.mirroring ? Color.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Row {
        id: actionButtons
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: row.showActionButton
        spacing: Style.space(4)

        // Connected-but-idle devices get both: either action is valid.
        // Hidden individually rather than picked by one ternary so a
        // connected-idle row can offer both at once.
        PanelActionButton {
          visible: !row.device.mirroring
          iconText: "󰐊"
          tooltipText: "Mirror"
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.mirror(row.device.id)
        }

        PanelActionButton {
          visible: row.device.connected
          iconText: "󰅖"
          tooltipText: "Disconnect"
          foreground: root.foreground
          hoverColor: root.urgent
          fontFamily: root.fontFamily
          onClicked: root.disconnectDevice(row.device.id)
        }
      }
    }
  }

  // Mutable — reassigned wholesale each time `config get` returns (see
  // configProcess below), never patched field-by-field.
  property var configState: ({ screenFillPercent: 92, turnScreenOff: false })

  Process {
    id: configProcess
    running: false
    command: [root.binPath, "config", "get"]
    stdout: StdioCollector {
      id: configStdout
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
  }

  Component.onCompleted: configProcess.running = true
}
