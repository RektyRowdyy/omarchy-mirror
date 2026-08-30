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

function tooltipFor(status) {
  switch (status.state) {
    case "wireless":
      return "Android Mirror\n" + status.address + " (wireless)\nClick to mirror • Right-click to disconnect"
    case "usb":
      return "Android Mirror\nUSB only — click to bootstrap wireless and mirror"
    case "offline":
      return "Android Mirror\nNo device found — click to search and connect"
    default:
      return "Android Mirror\nChecking…"
  }
}
