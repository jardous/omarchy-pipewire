# PipeWire Clock

Switch the PipeWire buffer size and sample rate from the Omarchy bar.
This also affects JACK clients using PipeWire, not a standalone JACK server.

![Bar showing 1024 frames at 48 kHz](preview.png)

## Dependencies

Built on Omarchy 4.6.1. Requires a running PipeWire session, `pw-top` and
`pw-metadata` (Arch package `pipewire`), and `stdbuf` (`coreutils`).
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
Period is one buffer in milliseconds, not round-trip latency. The XRUN/error
count sums `pw-top`'s ERR column across running nodes, so it can decrease
when a node stops. Click `PW` to reconnect after a PipeWire restart.

## Removal

Select **Auto** for both settings first if you want to release the overrides.

```sh
omarchy plugin remove jiri.pipewire
```

## Development

Run `node --test clock.test.mjs` and `omarchy plugin validate .`.
Node.js is only needed for tests.

## License

[MIT](LICENSE)
