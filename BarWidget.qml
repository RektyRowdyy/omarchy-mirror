import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Bar icon for the android-mirror CLI bundled in bin/. The icon itself only
// tracks connection state (for color) via the loaded Panel's proxied
// properties; all polling, device discovery, and actions live in Panel.qml.
// This split — and the injectPanel()/Loader wiring below — follows
// crmne.hyprmoncfg's BarWidget.qml exactly.
BarWidget {
  id: root
  moduleName: "io.github.rektyrowdyy.android-mirror"

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  function togglePanel() {
    if (panelLoader.item && panelLoader.item.toggle) panelLoader.item.toggle()
  }

  // Bar.qml's findPanelWidget() only recognizes a module slot as a summonable
  // panel if the *top-level* widget item exposes open()/close()/opened
  // directly — it never reaches into panelLoader.item itself. Without these
  // proxies, hotkey/IPC summon (and hover-follow between bar icons) silently
  // fails with "no live bar widget", even though the popup works fine when
  // triggered by a direct click on this icon.
  function open() {
    if (panelLoader.item && panelLoader.item.open) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item && panelLoader.item.close) panelLoader.item.close()
  }

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  readonly property var status: panelLoader.item ? panelLoader.item.status : ({ state: "unknown", address: null })
  readonly property bool anyMirroring: panelLoader.item ? panelLoader.item.anyMirroring === true : false

  readonly property color activeColor: bar ? bar.barForeground : Color.foreground
  readonly property color dimColor: Qt.darker(activeColor, 1.55)
  readonly property color urgentColor: bar ? bar.urgent : Color.urgent
  readonly property color iconColor: {
    if (status.state === "wireless") return activeColor
    if (status.state === "usb") return urgentColor
    return dimColor
  }

  // Accent is reserved for "actively mirroring" — matches the mirroring
  // highlight already used per-device in Panel.qml's DeviceRow — so a merely
  // connected-but-idle device doesn't look identical to one being mirrored.
  // The branch structure is shared with Panel.qml's identical badge via
  // Model.statusBadgeColorToken; only the token→color mapping differs here.
  readonly property color badgeColor: {
    switch (Model.statusBadgeColorToken(status.state, anyMirroring)) {
      case "accent": return Color.accent
      case "active": return activeColor
      case "urgent": return urgentColor
      default: return dimColor
    }
  }

  // Right click bypasses the popup entirely for a fast, single-click mirror
  // — the CLI's own discovery ladder handles picking the right device, same
  // as before this widget grew a device list.
  function launchNow() {
    if (!root.bar) return
    root.bar.run(Util.shellQuote(binPath) + " launch")
  }

  readonly property string binPath: Model.stripFileUrl(Qt.resolvedUrl("bin/android-mirror"))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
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
    opticalSize: Style.bar.iconCanvas + 6
    fontSize: Style.bar.iconFont + 4
    tooltipText: Model.tooltipFor(root.status)

    iconComponent: Component {
      Item {
        OpticalGlyph {
          id: barAndroidGlyph
          anchors.fill: parent
          text: button.text
          color: button.foreground
          fontFamily: button.fontFamily
          fontSize: button.fontSize
        }

        Text {
          anchors.right: barAndroidGlyph.right
          anchors.bottom: barAndroidGlyph.bottom
          anchors.rightMargin: -Style.space(1)
          anchors.bottomMargin: -Style.space(1)
          text: Model.statusBadgeGlyph(root.status.state, root.anyMirroring)
          color: root.badgeColor
          font.family: button.fontFamily
          font.pixelSize: Math.max(7, Math.round(button.fontSize * 0.45))
          font.bold: true
        }
      }
    }

    onPressed: function(b) {
      if (b === Qt.RightButton) root.launchNow()
      else if (b === Qt.MiddleButton) {
        if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh()
      } else root.togglePanel()
    }
  }
}
