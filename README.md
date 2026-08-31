# Control Center

A macOS-style dropdown for the Omarchy bar that consolidates your most-used toggles, MPRIS media controls, and live status from installed Omarchy plugins into a single accessible panel.

## Features

- **Now Playing** — MPRIS-aware media card with play/pause/prev/next (prefers `mpv` when present, falls back to any active player)
- **Quick toggles** — Wi-Fi, Bluetooth, Do Not Disturb, Night Light, Stay Awake
- **Status indicators** — Omarchy Reminders count, GPU Screen Recorder state, VoxType dictation state
- **Plugin sub-panels** — expands inline for installed plugins:
  - [srozen/omarchy-ufw](https://github.com/srozen/omarchy-ufw) — firewall toggle + recent blocks
  - [nosignal/omalava](https://github.com/nosignal/omalava) — Lava Lamp with palette / speed / blobs / quality controls
  - [ucmz851/omagpu](https://github.com/ucmz851/omagpu) — GPU overlay toggle
  - [techywilbur/workload](https://github.com/techywilbur/workload) — system workload monitor
  - [nosignal/network-scan](https://github.com/nosignal/network-scan) — network scanner
  - [akshar/radio-atlas](https://github.com/akshar/radio-atlas) — internet radio
  - [guiestrela/wallpaperomarchymanager](https://github.com/guiestrela/wallpaperomarchymanager) — animated wallpaper manager
- **Security section** — optional, powered by a user-supplied script (see Settings)
- **Graceful degradation** — any sub-plugin that isn't installed is silently hidden; the panel never breaks

## Requirements

- **Omarchy 4 (Quattro)** with the Quickshell-based bar
- `playerctl` for media controls (ships with most Omarchy installs)
- `bluetoothctl` for Bluetooth toggle
- Any of the listed third-party plugins you want exposed

## Install

```bash
omarchy plugin add https://github.com/EdgeIQ-Labs/omarchy-control-center --enable
omarchy restart shell
```

Or clone manually:

```bash
git clone https://github.com/EdgeIQ-Labs/omarchy-control-center.git \
  ~/.config/omarchy/plugins/io.github.edgeiq-labs.omarchy-control-center
omarchy plugin enable io.github.edgeiq-labs.omarchy-control-center
omarchy restart shell
```

## Configure

The widget is zero-config out of the box. One optional setting lives in `~/.config/omarchy/shell.json` under the bar entry:

```json
{
  "io.github.edgeiq-labs.omarchy-control-center": {
    "securityLogScript": "/path/to/your/security-log.sh"
  }
}
```

The script must print a single JSON object on stdout:

```json
{
  "ufw_active": true,
  "ufw_blocks": [{"time": "...", "src": "...", "dst": "...", "proto": "..."}],
  "elastic_active": false,
  "elastic_events": []
}
```

Leave the setting empty (the default) to hide the Security section entirely.

## Placement

Move the widget around the bar with the standard Omarchy CLI:

```bash
omarchy bar move io.github.edgeiq-labs.omarchy-control-center --section right
```

## Removal

```bash
omarchy plugin remove io.github.edgeiq-labs.omarchy-control-center
omarchy restart shell
```

## Design notes

- Accent color is inherited from the bar (`bar.accentColor`) so it matches your theme automatically
- Panel height is capped at `min(800, screen_height - bar_size - 24)` to stay on-screen on short displays
- Sub-panels expand inline instead of spawning nested popups — one click to see plugin controls
- The flickable scrolls when installed plugins exceed the cap

## License

MIT — see [LICENSE](LICENSE).
