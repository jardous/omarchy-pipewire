# PipeWire Clock: Pro audio on Omarchy

PipeWire Clock is a bar plugin for pro audio on Omarchy. Tune your interface
for recording, live monitoring or guitar processing, then watch for dropouts
while you play. Switch buffer size and sample rate without leaving your DAW.
This also affects JACK clients using PipeWire, not a standalone JACK server.

<img src="preview.png" width="376" alt="PipeWire Clock panel with startup modes, buffer, sample rate, XRUN counter and SSL 2 Mk II interface controls">

## Dependencies

Built on Omarchy 4.6.1. Requires a running PipeWire session, `pw-top` and
`pw-metadata` (Arch package `pipewire`), and `stdbuf` and `timeout` (`coreutils`).
Automatic reset on resume uses `gdbus` (`glib2`) and systemd-logind.
Interface profiles require `pactl` (`libpulse`) and `pipewire-pulse`.
Clock modes use Python 3 (`python`) and the standard PipeWire user configuration path.
Performance mode uses `powerprofilesctl` and a supported power profiles daemon.
For JACK applications, use `pipewire-jack`.

## Installation

```sh
omarchy plugin add https://github.com/jardous/omarchy-pipewire --enable
```

## Usage

Click the bar readout (`PW` on a vertical bar). Select a buffer from 32 to
2048 frames or a sample rate from 44.1 to 192 kHz. Choose **Auto** separately
for each setting to release its override. Changes affect the whole PipeWire
session and may briefly interrupt playback.

### Clock settings

- **Auto** at the top clears both live overrides and deletes the saved pair.
  Selecting a specific value afterwards starts a temporary override.
- **Temporary** lets you experiment until PipeWire restarts. An existing
  startup pair stays intact. The **Next start** line shows what will return.
- **Persistent** saves the current overrides immediately and remembers further
  buffer and rate selections. Select Temporary before experimenting again.
  Auto in either individual row leaves just that field under PipeWire control.

For example, choose 128 frames and 48 kHz, click Persistent, then choose
Temporary and try 64 frames. On a PipeWire restart or reboot you get 128 at
48 kHz again. Profile and power controls are separate.

Persistent writes `$XDG_CONFIG_HOME/pipewire/pipewire.conf.d/90-jiri-pipewire.conf`
(normally under `~/.config`). Its `context.exec` entries run `/usr/bin/pw-metadata`
with fixed numeric overrides when PipeWire starts, even if the bar isn't running.
The helper refuses to overwrite a modified or unrelated file at that path.

The highlighted buttons show the requested overrides. The readout shows a
running graph driver, preferring ALSA, or configured values while idle.
Period is one buffer in milliseconds, not round-trip latency.

- **Interface profiles:** Select HiFi or Pro Audio on cards offering both.
  Switching can interrupt playback and change port names or routing. Reopen
  the popup to refresh the list after connecting hardware.
- **Peak DSP:** The highest `pw-top` B/Q across running nodes in the current
  snapshot. At 100%, a single node uses the whole buffer period. This is not
  total CPU usage or the combined time of a processing chain.
- **XRUNs / errors:** The bar highlights when a node's ERR count increases.
  Each node starts at its first observed count. One dropout can affect several
  nodes. Reset clears only the widget's count and warning. After waking
  from sleep, the widget clears both automatically and takes the first
  complete snapshot as its new baseline. PipeWire's raw counters continue.
- **Audio performance:** On selects the system Performance power profile.
  Off selects Balanced. This changes system power use, not real-time priorities
  or Omarchy's saved AC and battery preferences.

If a setting stalls, the widget stops the command after three seconds,
allowing one more second for forced termination. Check the active setting
and click again to retry. Click `PW` to reconnect after a PipeWire restart.

## Removal

Select **Auto** under Clock settings before removal to clear the saved file
and release both overrides. If the plugin has already been removed, delete
only its generated `90-jiri-pipewire.conf` and restart PipeWire when convenient.
Interface and system power profiles remain as selected.

```sh
omarchy plugin remove jiri.pipewire
```

## Development

Run `node --test clock.test.mjs`, `python3 -B -m unittest test_settings`
and `omarchy plugin validate .`. The Python tests use private PipeWire sockets.
Node.js is only needed for tests.

## License

[MIT](LICENSE)
