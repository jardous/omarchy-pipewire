"""Manage only PipeWire Clock's own per-user startup overrides."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def startup(quantum, rate):
    """Render fixed executable paths and validated presets, never shell text."""
    if quantum not in (0, 32, 64, 128, 256, 512, 1024, 2048):
        raise ValueError("Unsupported buffer size")
    if rate not in (0, 44100, 48000, 88200, 96000, 176400, 192000):
        raise ValueError("Unsupported sample rate")
    lines = [f"# jiri.pipewire {quantum} {rate}", "context.exec = ["]
    for key, value in (("rate", rate), ("quantum", quantum)):
        # An Auto field must leave other clients free to select their own value.
        if value:
            lines.append(
                '  { path = "/usr/bin/pw-metadata" args = [ "-n" "settings" "0" '
                f'"clock.force-{key}" "{value}" ] }}'
            )
    return "\n".join([*lines, "]", ""])


def saved(path):
    """Refuse to replace an unrelated, edited, or linked configuration."""
    if path.is_symlink():
        raise ValueError("Refusing a linked drop-in")
    if not path.exists():
        return None
    if not path.is_file() or path.stat().st_size > 1024:
        raise ValueError("Unexpected configuration")
    data = path.read_bytes()
    header = re.match(rb"# jiri\.pipewire (\d{1,4}) (\d{1,6})\n", data)
    if not header:
        raise ValueError("Unknown configuration")
    pair = tuple(map(int, header.groups()))
    if data != startup(*pair).encode():
        raise ValueError("Modified configuration")
    return pair


def store(path, content):
    """Publish a complete file so PipeWire cannot read a partial update."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(content.encode())
            handle.flush()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def apply(path, action, *values):
    """Write changed live settings first and save only a confirmed pair."""
    previous = saved(path)
    if action == "status":
        print("none" if previous is None else f"{previous[0]} {previous[1]}")
        return
    if action == "auto" and not values:
        pair = (0, 0)
    elif action == "save" and len(values) == 2:
        pair = tuple(map(int, values))
    else:
        raise ValueError("Invalid clock action")
    content = startup(*pair)
    print(json.dumps({"event": "clock.apply", "action": action, "pair": pair}), file=sys.stderr)
    command = ["/usr/bin/pw-metadata", "-n", "settings", "0"]
    for key, value in zip(("clock.force-rate", "clock.force-quantum"), reversed(pair)):
        expected = f"key:'{key}' value:'{value}'"
        if expected not in subprocess.check_output([*command, key], text=True):
            subprocess.run([*command, key, str(value)], check=True, stdout=subprocess.DEVNULL)
            if expected not in subprocess.check_output([*command, key], text=True):
                raise RuntimeError(f"PipeWire did not confirm {key}")
    if action == "auto":
        if previous is not None:
            path.unlink()
    else:
        store(path, content)


if __name__ == "__main__":
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    try:
        if not config.is_absolute():
            raise ValueError("Expected an absolute configuration path")
        apply(config / "pipewire/pipewire.conf.d/90-jiri-pipewire.conf", *sys.argv[1:])
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(json.dumps({"event": "clock.error", "reason": str(error)}), file=sys.stderr)
        sys.exit(1)
