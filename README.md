# Android Mirror

Omarchy bar widget + CLI for mirroring an Android device wirelessly with
[scrcpy](https://github.com/Genymobile/scrcpy) — no cable, no fixed IP, no
manually hunting for the wireless-debugging port.

## Why this exists

Android 11+ Wireless debugging advertises a **random port** every time it's
toggled or the phone reboots — there's nothing to hardcode. This plugin
discovers the device over mDNS (`avahi-browse`), falls back to a cached
address or a USB bootstrap, then launches `scrcpy` sized to the phone's own
aspect ratio.

## Requirements

Install on the host:

```bash
omarchy pkg add scrcpy android-tools
```

- `avahi-daemon` running (ships enabled on Omarchy).
- The phone paired once: Settings → Developer options → Wireless debugging →
  **Pair device with pairing code**, then on the host:
  ```bash
  adb pair <ip>:<pairing-port>
  ```
  This only needs to happen once per phone/network — after that, discovery is
  automatic every time Wireless debugging is on.

## What the bar icon shows

| Color | Meaning |
|---|---|
| Bright (bar foreground) | Connected wirelessly |
| Urgent/accent | USB-only — click to bootstrap wireless |
| Dim | No device found |

- **Left click** — discover, connect, and launch scrcpy.
- **Right click** — disconnect.
- **Middle click** — force an immediate status refresh.

Hover for a tooltip with the live address.

## Settings

Configurable from the widget's settings panel (or directly in
`shell.json`'s bar-layout entry for this plugin):

| Setting | Default | Purpose |
|---|---|---|
| Refresh interval | 15s | How often the bar polls connection state |
| Window height (% of screen) | 92% | Passed to `scrcpy -m` — larger dimension, aspect-ratio preserved |
| Turn phone screen off while mirroring | off | Passes `--turn-screen-off` to scrcpy |

## Required local setup (not shipped in the plugin)

Omarchy plugins run inside the shared Quickshell process and can't register
Hyprland window rules or keybindings. Add these yourself, once:

**`~/.config/hypr/hyprland.lua`** — without this, Hyprland tiles the scrcpy
window and stretches it to fill its slot, destroying the phone's aspect ratio:

```lua
o.window("^(scrcpy)$", {
  float = true,
  center = true,
  keep_aspect_ratio = true,
  tag = "-default-opacity",
  opacity = "1 1",
})
```

**`~/.config/hypr/bindings.lua`** (optional, for a keyboard shortcut):

```lua
o.bind("SUPER + SHIFT + R", "Android mirror", "android-mirror launch")
```

The `android-mirror` CLI (`bin/android-mirror`) also works standalone from a
terminal — `android-mirror status|connect|launch|disconnect` — independent of
the bar widget or the keybinding.

## Development

```bash
scripts/dev-install.sh   # symlinks (or copies, if validation rejects the
                          # symlink) this repo into ~/.config/omarchy/plugins/
omarchy-plugin-validate ~/.config/omarchy/plugins/io.github.rektyrowdyy.android-mirror
```

Edits under a symlinked install hot-reload automatically; a copied install
needs `scripts/dev-install.sh` re-run after each change.

## License

MIT — see [LICENSE](LICENSE).
