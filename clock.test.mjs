import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"
import { spawnSync } from "node:child_process"

const clock = {}
vm.runInNewContext(readFileSync(new URL("./Clock.js", import.meta.url), "utf8"), clock)

/** Classify startup presets independently of observed graph rates. */
test("saved pair and temporary experiments", () => {
    const saved = clock.parseSaved("128 48000\n")
    assert.equal(clock.mode(saved, false, 128, 48000), "persistent")
    assert.equal(clock.mode(saved, true, 128, 48000), "temporary")
    assert.equal(clock.mode(saved, false, 64, 48000), "temporary")
    assert.equal(clock.mode(clock.parseSaved("none\n"), false, 0, 0), "auto")
    assert.equal(clock.mode(clock.parseSaved("0 48000"), false, 0, 48000), "persistent")
    assert.equal(clock.parseSaved("<img src=x>"), null)
    assert.equal(clock.parseSaved("32 99999"), null)
    assert.equal(clock.mode(null, false, 0, 0), "")
})

/** Exercise a hung helper that ignores termination, then a successful retry. */
test("stalled write releases the command slot", () => {
    const [tool, ...args] = clock.bounded([process.execPath, "-e", "process.on('SIGTERM', () => {}); setInterval(() => {}, 1000)"])
    const stalled = spawnSync(tool, args, {timeout: 6500})
    assert.ifError(stalled.error)
    assert.equal(stalled.status, 137)
    assert.equal(clock.writeError(stalled.status, 0), "timeout")
    assert.equal(clock.writeError(124, 0), "timeout")
    assert.equal(clock.writeError(1, 0), "failed")
    assert.equal(clock.writeError(0, 1), "failed")
    const [retry, ...params] = clock.bounded(["true"])
    assert.equal(clock.writeError(spawnSync(retry, params).status, 0), "")
})

/** Verify automatic mode and reject untrusted tooltip values. */
test("metadata", () => {
    assert.deepEqual([...clock.setting("update: id:0 key:'clock.force-rate' value:'0' type:''")], ["force-rate", 0])
    assert.equal(clock.setting("update: id:0 key:'clock.rate' value:'<img src=x>'"), null)
    assert.equal(clock.setting("update: id:1 key:'clock.rate' value:'48000'"), null)
})

/** Inactive nodes retain counters but do not contribute processing time. */
test("live graph", () => {
    const frame = clock.snapshot()
    clock.collect(frame, "S 1 32 44100 - - - 1.99 9 alsa_input.sleep")
    clock.collect(frame, "R 2 512 44100 - - - - 0 Dummy-Driver")
    clock.collect(frame, "R 3 128 48000 - - - - 2 S32LE 4 48000 alsa_input.hw_II_0")
    clock.collect(frame, "R 4 64 44100 - - - 1.12 1 + <img src=x>")
    clock.collect(frame, "R 5 0 0 - - - 0.02 0 + TONE3000")
    assert.equal(frame.quantum, 128)
    assert.equal(frame.rate, 48000)
    assert.equal(frame.peak, 112)
    assert.equal(frame.counters[4], 1)
})

/** Reconnects, resets and unrelated disappearing nodes must not inflate warnings. */
test("per-node relative errors", () => {
    const connecting = clock.snapshot()
    clock.collect(connecting, "C 71 0 0 --- --- --- --- 0 alsa_input.usb")
    assert.equal(clock.increments(connecting.counters, {71: 124}), 0)
    assert.equal(clock.increments({}, {71: 4}), 0)
    assert.equal(clock.increments({71: 4, 68: 8}, {71: 5, 78: 9}), 1)
    assert.equal(clock.increments({71: 5}, {71: 0}), 0)
    assert.equal(clock.increments({71: 0, 68: 1}, {71: 1, 68: 3}), 3)
})

/** Sleep can interrupt a frame while PipeWire retains or replaces its nodes. */
test("resume clears the alert and counts only changes after a complete frame", () => {
    const widget = {errors: 12, live: clock.snapshot(), frame: clock.snapshot()}
    const signal = "/org/freedesktop/login1: org.freedesktop.login1.Manager."
    const header = "S  ID  QUANT RATE WAIT BUSY W/Q B/Q ERR FORMAT NAME"
    widget.live.counters[59] = 4
    clock.monitorLine(widget, "R 59 1024 48000 - - - 0.1 8 alsa_output.usb")
    clock.handleSleepSignal(widget, signal + "PrepareForSleep (true,)")
    clock.handleSleepSignal(widget, signal + "PrepareForShutdown (false,)")
    assert.equal(widget.errors, 12)
    clock.handleSleepSignal(widget, signal + "PrepareForSleep (false,)")
    assert.equal(widget.errors, 0)
    clock.monitorLine(widget, "R 84 0 0 - - - 0.1 1 + REAPER")
    clock.monitorLine(widget, header)
    clock.monitorLine(widget, "R 59 1024 48000 - - - 0.1 29 alsa_output.usb")
    clock.monitorLine(widget, "R 84 0 0 - - - 0.1 26 + REAPER")
    clock.monitorLine(widget, header)
    assert.equal(widget.errors, 0)
    assert.equal(widget.live.rate, 48000)
    clock.monitorLine(widget, "R 59 1024 48000 - - - 0.1 30 alsa_output.usb")
    clock.monitorLine(widget, header)
    assert.equal(widget.errors, 1)
})

/** Only interfaces offering both profiles should expose controls. */
test("card selection and commands", () => {
    const card = {name: "alsa_card.usb-SSL_2-00", active_profile: "pro-audio",
        properties: {"device.description": "<img src=x>"},
        profiles: {HiFi: {available: true}, "pro-audio": {available: true}}}
    const devices = clock.interfaces(JSON.stringify([card, {...card, profiles: {off: {}}}, {...card, name: "--server=x"}]))
    assert.equal(devices.length, 1)
    assert.ok(!devices[0].label.includes("<"))
    assert.equal(devices[0].active, "pro-audio")
    assert.deepEqual([...clock.profileCommand(devices[0], "HiFi")], ["pactl", "set-card-profile", card.name, "HiFi"])
    assert.throws(() => clock.profileCommand(devices[0], "off"))
    assert.throws(() => clock.profileCommand({...devices[0], pro: false}, "pro-audio"))
    assert.throws(() => clock.interfaces("{}"))
    assert.throws(() => clock.interfaces("x".repeat(2097153)))
})

/** Verify both independent reset commands and prevent invalid writes. */
test("presets", () => {
    for (const [key, values] of [["force-rate", clock.rates], ["force-quantum", clock.buffers]]) {
        assert.ok(values.includes(0))
        for (const value of values)
            assert.deepEqual([...clock.command(key, value)], ["pw-metadata", "-n", "settings", "0", "clock." + key, String(value)])
    }
    assert.throws(() => clock.command("rate", 0))
    assert.throws(() => clock.command("force-rate", 128))
})
