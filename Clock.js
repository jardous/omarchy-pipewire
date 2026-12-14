var buffers = [0, 32, 64, 128, 256, 512, 1024, 2048]
var rates = [0, 44100, 48000, 88200, 96000, 176400, 192000]

/** Accept only numeric clock settings, never raw metadata or node names. */
function setting(line) {
    const m = /^update: id:0 key:'clock\.(quantum|rate|force-quantum|force-rate)' value:'(\d{1,7})'/.exec(line)
    return m ? [m[1], Number(m[2])] : null
}

/** Select a running hardware driver ahead of the dummy clock. Followers
 * report requested timing, not the actual period, but can also have XRUNs. */
function collect(frame, line) {
    const cols = line.trim().split(/\s+/, 10)
    if (cols[0] !== "R" || !/^\d+$/.test(cols[8])) return
    frame.errors += Number(cols[8])
    const priority = /\balsa_(input|output)\./.test(line) ? 2 : 1
    if (priority <= frame.priority || /\s\+\s/.test(line)) return
    if (!/^[1-9]\d{0,5}$/.test(cols[2]) || !/^[1-9]\d{0,6}$/.test(cols[3])) return
    frame.priority = priority
    frame.quantum = Number(cols[2])
    frame.rate = Number(cols[3])
}

/** Only explicit menu choices may change the system-wide graph. */
function command(key, value) {
    const options = key === "force-rate" ? rates : key === "force-quantum" ? buffers : []
    if (!options.includes(value)) throw new Error("Invalid PipeWire preset")
    return ["pw-metadata", "-n", "settings", "0", "clock." + key, String(value)]
}
