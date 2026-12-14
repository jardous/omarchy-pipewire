# PipeWire Clock: Pro audio on Omarchy

PipeWire Clock is a bar plugin for pro audio on Omarchy. Tune your interface
for recording, live monitoring or guitar processing, then watch for dropouts
while you play. Switch buffer size and sample rate without leaving your DAW.
This also affects JACK clients using PipeWire, not a standalone JACK server.

![Bar showing 1024 frames at 48 kHz](preview.png)

## Dependencies

Built on Omarchy 4.6.1. Requires a running PipeWire session, `pw-top` and
`pw-metadata` (Arch package `pipewire`), and `stdbuf` and `timeout` (`coreutils`).
Interface profiles require `pactl` (`libpulse`) and `pipewire-pulse`.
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
session and may briefly interrupt playback. No configuration files are edited.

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
  nodes. Reset clears only the widget's count and warning.
- **Audio performance:** On selects the system Performance power profile.
  Off selects Balanced. This changes system power use, not real-time priorities
  or Omarchy's saved AC and battery preferences.

If a setting stalls, the widget stops the command after three seconds,
allowing one more second for forced termination. Check the active setting
and click again to retry. Click `PW` to reconnect after a PipeWire restart.

## Removal

Select **Auto** for both settings first if you want to release the overrides.
Interface and system power profiles remain as selected.

```sh
omarchy plugin remove jiri.pipewire
```

## Development

Run `node --test clock.test.mjs` and `omarchy plugin validate .`.
Node.js is only needed for tests.

## License

[MIT](LICENSE)
