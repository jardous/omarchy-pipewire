import QtQuick
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Clock.js" as Clock

BarWidget {
    id: root
    moduleName: "jiri.pipewire"
    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight
    property bool popupOpen: false
    property string writeError: ""
    readonly property string helper: decodeURIComponent(Qt.resolvedUrl("settings.py").toString().replace(/^file:\/\//, ""))
    property var saved: null
    property bool temporary: false
    readonly property string mode: Clock.mode(saved, temporary, config["force-quantum"], config["force-rate"])
    readonly property bool canEdit: online && !writer.running && !reader.running && saved !== null
    property var config: ({})
    property var frame: Clock.snapshot()
    property var live: Clock.snapshot()
    property int errors: 0
    property var cards: []
    property bool cardError: false
    readonly property string errorText: strings.t("errors").arg(Commons.I18n.formatNumber(errors))
    readonly property bool online: metadata.running && monitor.running && !!config.rate && !!config.quantum
    readonly property int quantum: live.quantum || config["force-quantum"] || config.quantum || 0
    readonly property int rate: live.rate || config["force-rate"] || config.rate || 0
    readonly property string stats: live.rate
        ? strings.t("stats").arg(Commons.I18n.formatNumber(1000 * quantum / rate, 2)).arg(live.peak < 0 ? "?" : Commons.I18n.formatNumber(live.peak))
        : strings.t("idle")

    Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
    onPopupOpenChanged: {
        if (popupOpen) {
            discovery.running = true
            if (!writer.running) reader.running = true
        }
    }

    /** Run only the bundled helper with literal arguments. */
    function settingsCommand(action, values) {
        return ["/usr/bin/python3", "-I", helper, action].concat(values)
    }

    /** Preserve the startup pair during temporary low-latency experiments. */
    function chooseMode(choice) {
        if (!canEdit) return
        if (choice === "temporary") {
            temporary = true
            writeError = ""
        } else if (choice === "auto") {
            applyCommand(settingsCommand("auto", []))
        } else if (choice === "persistent") {
            applyCommand(settingsCommand("save", [String(config["force-quantum"]), String(config["force-rate"])]))
        }
    }

    /** Persist only changes explicitly made in Persistent mode. */
    function choosePreset(key, value) {
        if (!canEdit) return
        if (mode === "persistent") {
            const frames = key === "force-quantum" ? value : config["force-quantum"]
            const hz = key === "force-rate" ? value : config["force-rate"]
            applyCommand(settingsCommand("save", [String(frames), String(hz)]))
        } else {
            applyCommand(Clock.command(key, value))
        }
    }

    Process {
        id: reader
        command: Clock.bounded(root.settingsCommand("status", []))
        stdout: StdioCollector {
            onStreamFinished: root.saved = Clock.parseSaved(text)
        }
        onExited: (code, status) => {
            if (code !== 0 || status !== 0) {
                root.saved = null
                console.error(JSON.stringify({event: "pipewire.settings_read_failed", code, status}))
            }
        }
    }

    /** Let the shell dismiss the popup on outside clicks. */
    function close() { popupOpen = false }

    /** Format common fractional kHz rates without trailing zeros. */
    function khz(hz: int): string {
        return Commons.I18n.formatNumber(hz / 1000, hz % 1000 ? 1 : 0)
    }

    /** Serialize changes so an earlier response cannot overwrite a later choice. */
    function applyCommand(args) {
        if (!online || writer.running) return
        writer.tool = args[0]
        writer.command = Clock.bounded(args)
        writeError = ""
        console.info(JSON.stringify({event: "pipewire.change", tool: args[0], value: args[args.length - 1]}))
        writer.running = true
    }

    Process {
        id: discovery
        command: Clock.bounded(["pactl", "-f", "json", "list", "cards"])
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.cards = Clock.interfaces(text)
                    root.cardError = false
                } catch (error) {
                    root.cards = []
                    root.cardError = true
                    console.error(JSON.stringify({event: "pipewire.invalid_cards"}))
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0 || status !== 0) {
                root.cardError = true
                root.cards = []
                console.error(JSON.stringify({event: "pipewire.discovery_failed", code, status}))
            }
        }
    }

    Process {
        id: writer
        property string tool: ""
        onExited: (code, status) => {
            root.writeError = Clock.writeError(code, status)
            if (root.writeError)
                console.error(JSON.stringify({event: "pipewire.write_failed", tool: writer.tool, reason: root.writeError, code, status}))
            if (writer.tool === "pactl") discovery.running = true
            if (writer.tool === "/usr/bin/python3") {
                if (!root.writeError) root.temporary = false
                reader.running = true
            }
        }
    }

    Process {
        id: metadata
        command: ["stdbuf", "-oL", "pw-metadata", "-m", "-n", "settings"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const pair = Clock.setting(line)
                if (!pair) return
                const next = Object.assign({}, root.config)
                next[pair[0]] = pair[1]
                root.config = next
            }
        }
        onExited: code => {
            root.config = {}
            root.temporary = false
            root.close()
            console.error(JSON.stringify({event: "pipewire.metadata_exit", code}))
        }
    }

    Process {
        command: ["stdbuf", "-oL", "gdbus", "monitor", "--system",
                  "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        running: true
        stdout: SplitParser {
            onRead: line => Clock.handleSleepSignal(root, line)
        }
        onExited: code => console.error(JSON.stringify({event: "pipewire.sleep_monitor_exit", code}))
    }

    Process {
        id: monitor
        command: ["stdbuf", "-oL", "pw-top", "-b"]
        running: true
        stdout: SplitParser {
            onRead: line => Clock.monitorLine(root, line)
        }
        onExited: code => {
            root.live = Clock.snapshot()
            root.frame = Clock.snapshot()
            root.close()
            console.error(JSON.stringify({event: "pipewire.monitor_exit", code}))
        }
    }

    WidgetButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: !root.online ? "PW" : root.vertical ? "PW"
            : Commons.I18n.formatNumber(root.quantum) + " / " + root.khz(root.rate) + " kHz"
        active: root.errors > 0
        tooltipText: root.online ? "PipeWire · " + root.stats + "\n" + root.errorText : strings.t("offline")
        onPressed: {
            if (root.online) root.popupOpen = !root.popupOpen
            else {
                if (!metadata.running) metadata.running = true
                if (!monitor.running) monitor.running = true
            }
        }
    }

    component Label: Text {
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        width: parent.width
        wrapMode: Text.Wrap
    }

    component Choices: Grid {
        id: choices
        required property string keyName
        required property var options
        width: parent.width
        columns: 4
        spacing: Style.space(4)
        Repeater {
            model: choices.options
            delegate: Button {
                required property int modelData
                width: (choices.width - 3 * choices.spacing) / 4
                horizontalPadding: Style.space(3)
                bordered: true
                selected: root.config[choices.keyName] === modelData
                enabled: root.canEdit
                text: !modelData ? strings.t("auto") : choices.keyName === "force-rate"
                    ? root.khz(modelData) : Commons.I18n.formatNumber(modelData)
                onClicked: root.choosePreset(choices.keyName, modelData)
            }
        }
    }

    component ProfileButton: Button {
        required property var card
        required property string profile
        width: (parent.width - Style.space(4)) / 2
        text: profile === "HiFi" ? "HiFi" : "Pro Audio"
        selected: card.active === profile
        bordered: true
        enabled: !selected && !writer.running && !discovery.running && (profile === "HiFi" ? card.hifi : card.pro)
        onClicked: root.applyCommand(Clock.profileCommand(card, profile))
    }

    PopupCard {
        id: popup
        anchorItem: root
        bar: root.bar
        owner: root
        open: root.popupOpen
        contentWidth: popup.fittedContentWidth(Style.space(380))
        contentHeight: popup.fittedContentHeight(column.implicitHeight)
        Column {
            id: column
            width: parent.width
            spacing: Style.space(8)
            Label { text: "PipeWire · " + Commons.I18n.formatNumber(root.quantum) + " / " + root.khz(root.rate) + " kHz"; font.bold: true }
            Label { text: root.stats }
            Row {
                width: parent.width
                spacing: Style.space(4)
                Label {
                    width: parent.width - reset.width - parent.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.errorText
                    color: root.errors ? Commons.Color.urgent : Commons.Color.popups.text
                }
                Button {
                    id: reset
                    text: strings.t("reset")
                    bordered: true
                    onClicked: root.errors = 0
                }
            }
            Label { text: strings.t("mode"); font.bold: true }
            Row {
                id: modes
                width: parent.width
                spacing: Style.space(4)
                Repeater {
                    model: ["auto", "temporary", "persistent"]
                    delegate: Button {
                        required property string modelData
                        width: (modes.width - 2 * modes.spacing) / 3
                        horizontalPadding: Style.space(2)
                        text: strings.t(modelData)
                        tooltipText: strings.t(modelData + "Hint")
                        selected: root.mode === modelData
                        enabled: root.canEdit
                        bordered: true
                        onClicked: root.chooseMode(modelData)
                    }
                }
            }
            Label {
                visible: !reader.running
                text: !root.saved ? strings.t("settingsError")
                    : !root.saved.length ? strings.t("notSaved")
                    : strings.t("nextStart")
                        .arg(root.saved[0] ? Commons.I18n.formatNumber(root.saved[0]) : strings.t("auto"))
                        .arg(root.saved[1] ? root.khz(root.saved[1]) + " kHz" : strings.t("auto"))
            }
            Label { text: strings.t("buffer"); font.bold: true }
            Choices { keyName: "force-quantum"; options: Clock.buffers }
            Label { text: strings.t("rate"); font.bold: true }
            Choices { keyName: "force-rate"; options: Clock.rates }
            Repeater {
                model: root.cards
                delegate: Column {
                    id: device
                    required property var modelData
                    width: column.width
                    spacing: Style.space(4)
                    Label { text: device.modelData.label; font.bold: true }
                    Row {
                        width: parent.width
                        spacing: Style.space(4)
                        ProfileButton { card: device.modelData; profile: "HiFi" }
                        ProfileButton { card: device.modelData; profile: "pro-audio" }
                    }
                }
            }
            Label { visible: root.cardError; text: strings.t("cardError") }
            Button {
                width: parent.width
                visible: PowerProfiles.hasPerformanceProfile
                enabled: !writer.running
                bordered: true
                selected: PowerProfiles.profile === PowerProfile.Performance
                text: strings.t(selected ? "performanceOn" : "performanceOff")
                tooltipText: strings.t(selected ? "toBalanced" : "toPerformance")
                onClicked: root.applyCommand(["powerprofilesctl", "set", selected ? "balanced" : "performance"])
            }
            Label {
                visible: root.writeError !== ""
                text: visible ? strings.t(root.writeError) : ""
                color: Commons.Color.urgent
            }
        }
    }
}
