var buffers = [0, 32, 64, 128, 256, 512, 1024, 2048]
var rates = [0, 44100, 48000, 88200, 96000, 176400, 192000]

/** Never send unvalidated status text into the panel. */
function parseSaved(text) {
    if (text.trim() === "none") return []
    const pair = /^(\d{1,4}) (\d{1,6})$/.exec(text.trim())
    if (!pair || !buffers.includes(Number(pair[1])) || !rates.includes(Number(pair[2]))) return null
    return [Number(pair[1]), Number(pair[2])]
}

/** An external change should never silently become the next startup setting. */
function mode(saved, temporary, quantum, rate) {
    if (!saved) return ""
    if (temporary) return "temporary"
    if (saved.length === 2 && saved[0] === quantum && saved[1] === rate) return "persistent"
    if (saved.length === 0 && quantum === 0 && rate === 0) return "auto"
    return "temporary"
}

/** Bound one-shot calls without interrupting continuous graph monitors. */
function bounded(args) {
    return ["timeout", "--foreground", "--kill-after=1s", "3s"].concat(args)
}

/** GNU timeout reports 124 on expiry or 137 after forced termination. */
function writeError(code, status) {
    if (code === 124 || code === 137) return "timeout"
    return code === 0 && status === 0 ? "" : "failed"
}

/** Accept only numeric clock settings, never raw metadata or node names. */
function setting(line) {
    const m = /^update: id:0 key:'clock\.(quantum|rate|force-quantum|force-rate)' value:'(\d{1,7})'/.exec(line)
    return m ? [m[1], Number(m[2])] : null
}

/** Start an independent snapshot for each pw-top refresh. */
function snapshot() {
    return {priority: 0, counters: {}, peak: -1}
}

/** Select a running hardware driver ahead of the dummy clock. Followers
 * report requested timing, not the actual period, but can also have XRUNs. */
function collect(frame, line) {
    const cols = line.trim().split(/\s+/, 10)
    // Connecting nodes report placeholder zeroes before publishing their real counters.
    if (cols[0] === "C") return
    if (!/^\d{1,10}$/.test(cols[1]) || !/^\d{1,10}$/.test(cols[8])) return
    // Keep idle nodes in the baseline so resuming cannot recount old errors.
    frame.counters[cols[1]] = Number(cols[8])
    if (cols[0] !== "R") return
    if (/^\d{1,5}(\.\d+)?$/.test(cols[7]))
        frame.peak = Math.max(frame.peak, Math.round(Number(cols[7]) * 100))
    const priority = /\balsa_(input|output)\./.test(line) ? 2 : 1
    if (priority <= frame.priority || /\s\+\s/.test(line)) return
    if (!/^[1-9]\d{0,5}$/.test(cols[2]) || !/^[1-9]\d{0,6}$/.test(cols[3])) return
    frame.priority = priority
    frame.quantum = Number(cols[2])
    frame.rate = Number(cols[3])
}

/** Ignore sleep entry and unrelated logind signals. Discard any partial frame
 * so only a complete post-wake snapshot can establish the new baseline. */
function handleSleepSignal(widget, line) {
    if (line.trim() !== "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)") return
    widget.errors = 0
    widget.live = snapshot()
    widget.frame = null
}

/** Publish only complete snapshots so followers never flash on the bar. */
function monitorLine(widget, line) {
    if (/^S\s+ID\s+QUANT/.test(line)) {
        if (widget.frame !== null) {
            widget.errors += increments(widget.live.counters, widget.frame.counters)
            widget.live = widget.frame
        }
        widget.frame = snapshot()
    } else if (widget.frame !== null) {
        collect(widget.frame, line)
    }
}

/** Count increases only. A replacement node starts a new baseline. */
function increments(previous, current) {
    let total = 0
    for (const id of Object.keys(current)) {
        if (previous[id] !== undefined)
            total += Math.max(0, current[id] - previous[id])
    }
    return total
}

/** Exclude webcams and HDMI devices without a HiFi / Pro Audio pair. */
function interfaces(raw) {
    if (raw.length > 2097152) throw new Error("Card response too large")
    const cards = JSON.parse(raw)
    if (!Array.isArray(cards) || cards.length > 128) throw new Error("Invalid card list")
    const result = []
    for (const card of cards) {
        if (!card || typeof card.name !== "string" || !/^alsa_card\.[a-zA-Z0-9_.:-]{1,240}$/.test(card.name)) continue
        const profiles = card.profiles
        if (!profiles || !profiles.HiFi || !profiles["pro-audio"]) continue
        const label = card.properties && card.properties["device.description"]
        result.push({
            name: card.name,
            label: typeof label === "string" && label.length ? label.slice(0, 80).replace(/[\x00-\x1f<>]/g, "") : card.name,
            active: ["HiFi", "pro-audio"].includes(card.active_profile) ? card.active_profile : "",
            hifi: profiles.HiFi.available === true,
            pro: profiles["pro-audio"].available === true
        })
    }
    return result
}

/** Target the stable ALSA name rather than a potentially recycled card index. */
function profileCommand(card, profile) {
    if (!((profile === "HiFi" && card.hifi) || (profile === "pro-audio" && card.pro)))
        throw new Error("Unavailable profile")
    return ["pactl", "set-card-profile", card.name, profile]
}

/** Only explicit menu choices may change the system-wide graph. */
function command(key, value) {
    const options = key === "force-rate" ? rates : key === "force-quantum" ? buffers : []
    if (!options.includes(value)) throw new Error("Invalid PipeWire preset")
    return ["pw-metadata", "-n", "settings", "0", "clock." + key, String(value)]
}
