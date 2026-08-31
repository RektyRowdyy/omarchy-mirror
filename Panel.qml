import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Popup content for the android-mirror bar widget, styled after
// crmne.hyprmoncfg's compact popover: a KeyboardPanel anchored under the bar
// icon, a hero row, a device list, and an options section. Loaded by
// BarWidget.qml's Loader, which also injects `bar`, `settings`, and
// `anchorItem` (see injectPanel() there).
//
// All polling, CLI process handling, and mutating actions live in Service.qml
// (svc below) — this file only holds layout and keyboard-navigation state,
// matching the Panel+Service split used by plugins/panels/tailscale and
// plugins/panels/dropbox in the shell itself. `status`, `anyMirroring`, and
// `refresh()` are re-exposed on root because BarWidget.qml reaches into
// `panelLoader.item.*` directly (it has no reference to `svc`).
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

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Accent is reserved for "actively mirroring" — matches the mirroring
  // highlight already used per-device in DeviceRow — so a merely
  // connected-but-idle device doesn't look identical to one being mirrored.
  // The branch structure is shared with BarWidget.qml's identical badge via
  // Model.statusBadgeColorToken; only the token→color mapping differs here.
  readonly property color heroBadgeColor: {
    switch (Model.statusBadgeColorToken(svc.status.state, svc.anyMirroring)) {
      case "accent": return Color.accent
      case "active": return root.foreground
      case "urgent": return root.urgent
      default: return root.dim
    }
  }

  readonly property var status: svc.status
  readonly property bool anyConnected: svc.anyConnected
  readonly property bool anyMirroring: svc.anyMirroring

  // Single reveal switch for the whole panel — every masked value (address,
  // port, serial) shows or hides together, same granularity as the eye
  // toggle in qs-bitwarden-cli.
  property bool revealed: false

  property int cursorIndex: 0
  property bool cursorActive: false

  function refresh() {
    svc.refresh()
  }

  function openFromHotkey() {
    open()
  }

  // The base Panel's switchPanel (Ui/Panel.qml) passes `root` — the Panel
  // itself — as the owner to look up in the bar's slot table, but Bar.qml
  // matches slots against the *BarWidget*. Since this popup is loaded via a
  // Loader from BarWidget.qml rather than being the bar widget itself, that
  // lookup always misses and Tab-to-next-panel silently does nothing.
  // Override with the same barIdentity fix weather/Panel.qml uses.
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  onOpenedChanged: if (opened) svc.refresh()

  // --- keyboard navigation ----------------------------------------------

  function rowCount() {
    return svc.devices.length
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
    svc.mirror(svc.devices[root.cursorIndex].id)
  }

  // The device the reveal-detail block describes: the connected one if any,
  // else the first row. Kept as a function (not a property) since it's only
  // evaluated while the reveal block is visible.
  function selectedDeviceForDetail() {
    for (var i = 0; i < svc.devices.length; i++) {
      if (svc.devices[i].connected) return svc.devices[i]
    }
    return svc.devices.length > 0 ? svc.devices[0] : null
  }

  Service {
    id: svc
    bar: root.bar
    settings: root.settings
    panelOpen: root.opened
  }

  // The device list can shrink out from under a selected/hovered cursor
  // position (a device disconnects, discovery drops one) — keep it in
  // bounds rather than pointing past the end of the array.
  Connections {
    target: svc
    function onDevicesChanged() {
      if (root.cursorIndex >= svc.devices.length) root.cursorIndex = Math.max(0, svc.devices.length - 1)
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
              text: Model.statusBadgeGlyph(svc.status.state, svc.anyMirroring)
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
                if (svc.status.state === "wireless") return "Connected wirelessly"
                if (svc.status.state === "usb") return "USB only"
                if (svc.status.state === "offline") return "No device connected"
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
          visible: svc.lastError !== ""
          width: parent.width
          text: svc.lastError
          textFormat: Text.PlainText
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
          visible: svc.devices.length > 0

          Repeater {
            model: svc.devices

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
          visible: svc.devices.length === 0

          Column {
            width: parent.width
            spacing: Style.space(2)

            Text {
              width: parent.width
              text: svc.busy ? "Searching…" : "No devices found"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }
            Text {
              width: parent.width
              text: "Enable Wireless debugging on your phone, then scan"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }
          }

          ActionRow {
            width: parent.width
            icon: "󰑐"
            title: svc.busy ? "Searching…" : "Refresh"
            subtitle: "Scan for nearby devices"
            enabled: !svc.busy
            opacity: svc.busy ? 0.55 : 1.0
            onActivated: svc.refresh()
          }

          ActionRow {
            width: parent.width
            visible: svc.usbSerials.length > 0
            icon: "󰕓"
            title: "Bootstrap over USB"
            subtitle: svc.usbSerials.length + " device(s) attached over USB"
            onActivated: svc.mirror(svc.usbSerials[0])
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
          // turnScreenOff is only read when scrcpy starts (bin/android-mirror
          // cmd_launch), so flipping it mid-session can't affect an
          // already-open mirror window — disable rather than let it look
          // like it did something.
          enabled: !svc.anyMirroring
          opacity: enabled ? 1.0 : 0.55
          label: "Turn screen off"
          description: "While mirroring"
          checked: svc.configState.turnScreenOff
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: svc.setConfig("turnScreenOff", !svc.configState.turnScreenOff)
        }

        Column {
          width: parent.width
          spacing: Style.space(6)
          // Like turnScreenOff, screenFillPercent only feeds compute_max_size
          // at scrcpy launch (bin/android-mirror cmd_launch) — dragging it
          // while a device is already mirroring can't resize that window.
          enabled: !svc.anyMirroring
          opacity: enabled ? 1.0 : 0.55

          Text {
            text: "Window height: " + svc.configState.screenFillPercent + "% of screen"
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
            step: 1
            value: svc.configState.screenFillPercent
            onReleased: function(v) { svc.setConfig("screenFillPercent", Math.round(v)) }
          }
        }

        // Shared hint for both options above — both only take effect on the
        // next mirror launch, so state it once rather than duplicating it
        // under the toggle and under the slider.
        Text {
          visible: svc.anyMirroring
          width: parent.width
          text: "Disconnect to change options — they apply on the next mirror launch"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        Column {
          width: parent.width
          spacing: Style.space(14)
          visible: root.revealed && svc.devices.length > 0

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
      textFormat: Text.PlainText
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
    // fill/currentFill deliberately not overridden here: CursorSurface's own
    // defaults already derive from `foreground` (set above), so redeclaring
    // them added nothing when `bar` is set and made rows unhighlightable
    // when it's null.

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
          svc.disconnectDevice(row.device.id)
        } else {
          svc.mirror(row.device.id)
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
          textFormat: Text.PlainText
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
          onClicked: svc.mirror(row.device.id)
        }

        PanelActionButton {
          visible: row.device.connected
          iconText: "󰅖"
          tooltipText: "Disconnect"
          foreground: root.foreground
          hoverColor: root.urgent
          fontFamily: root.fontFamily
          onClicked: svc.disconnectDevice(row.device.id)
        }
      }
    }
  }
}
