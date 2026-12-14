import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

const clock = {}
vm.runInNewContext(readFileSync(new URL("./Clock.js", import.meta.url), "utf8"), clock)

/** Verify automatic mode and reject untrusted tooltip values. */
test("metadata", () => {
    assert.deepEqual([...clock.setting("update: id:0 key:'clock.force-rate' value:'0' type:''")], ["force-rate", 0])
    assert.equal(clock.setting("update: id:0 key:'clock.rate' value:'<img src=x>'"), null)
    assert.equal(clock.setting("update: id:1 key:'clock.rate' value:'48000'"), null)
})

/** Ignore inactive nodes and requested timing while retaining follower errors. */
test("live graph", () => {
    const frame = {priority: 0, errors: 0}
    clock.collect(frame, "S 1 32 44100 - - - - 9 alsa_input.sleep")
    clock.collect(frame, "R 2 512 44100 - - - - 0 Dummy-Driver")
    clock.collect(frame, "R 3 128 48000 - - - - 2 S32LE 4 48000 alsa_input.hw_II_0")
    clock.collect(frame, "R 4 64 44100 - - - - 1 + <img src=x>")
    assert.deepEqual(frame, {priority: 2, quantum: 128, rate: 48000, errors: 3})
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
