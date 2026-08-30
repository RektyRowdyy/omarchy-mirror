// Pure helpers for the Android Mirror bar widget. Kept out of QML so the
// parsing logic can be reasoned about (and unit-tested) without a running
// Quickshell process.

// Parses the JSON line printed by `android-mirror status`
// ({"state": "wireless"|"usb"|"offline", "address": "ip:port"|null}).
// Never throws: malformed or missing output collapses to an "unknown" state
// so the widget can render *something* rather than getting stuck mid-refresh.
function parseStatus(text) {
  try {
    var obj = JSON.parse(text)
    if (obj && typeof obj === "object" && typeof obj.state === "string") {
      return {
        state: obj.state,
        address: typeof obj.address === "string" ? obj.address : null
      }
    }
  } catch (e) {
    // fall through to the unknown default below
  }
  return { state: "unknown", address: null }
}

// Badge glyph overlaid on the android glyph, distinguishing connection state
// at a glance instead of relying on color tint alone. Shared by BarWidget.qml
// (bar icon) and Panel.qml (hero row) so the two stay in sync.
//
// `mirroring` takes priority over `state`: the top-level state only tracks
// transport (wireless/usb/offline), so a device that's actively mirroring
// and one that's merely connected-but-idle both report state "wireless" —
// without this they'd render as the same checkmark badge.
function statusBadgeGlyph(state, mirroring) {
  if (mirroring) return "󰐊"
  switch (state) {
    case "wireless": return "󰄬"
    case "usb": return "󰕓"
    case "offline": return "󰤮"
    default: return "󰑐" // unknown/checking
  }
}

function tooltipFor(status) {
  switch (status.state) {
    case "wireless":
      return "Android Mirror\nConnected wirelessly\nClick for devices • Right-click to mirror now"
    case "usb":
      return "Android Mirror\nUSB only\nClick for devices • Right-click to bootstrap wireless"
    case "offline":
      return "Android Mirror\nNo device found\nClick to search and connect"
    default:
      return "Android Mirror\nChecking…"
  }
}

// Parses the JSON printed by `android-mirror devices`
// ({devices: [...], usbSerials: [...]}). Never throws: malformed or missing
// output collapses to an empty list so the panel can render the empty state
// instead of getting stuck mid-refresh.
function parseDevices(text) {
  try {
    var obj = JSON.parse(text)
    if (obj && typeof obj === "object" && Array.isArray(obj.devices)) {
      return {
        devices: obj.devices.filter(function(d) { return d && typeof d.id === "string" }),
        usbSerials: Array.isArray(obj.usbSerials) ? obj.usbSerials : []
      }
    }
  } catch (e) {
    // fall through to the empty default below
  }
  return { devices: [], usbSerials: [] }
}

// One-line status text for a device row. The address/port itself lives in
// the details section at the bottom of the panel (see InfoRow "Address" in
// Panel.qml) — this subtitle is transport/connection state only.
function subtitleFor(device) {
  var parts = []
  if (device.transport === "usb") parts.push("USB")
  if (device.mirroring) parts.push("Mirroring")
  else if (device.connected) parts.push("Connected")
  else parts.push("Available")
  return parts.join(" • ")
}
