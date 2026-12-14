import QtQuick
import Quickshell.Io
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
    property bool failed: false
    property var config: ({})
    property var frame: ({priority: 0, errors: 0})
    property var live: ({})
    readonly property bool online: metadata.running && monitor.running && !!config.rate && !!config.quantum
    readonly property int quantum: live.quantum || config["force-quantum"] || config.quantum || 0
    readonly property int rate: live.rate || config["force-rate"] || config.rate || 0
    readonly property string stats: live.rate
        ? strings.t("stats").arg(Commons.I18n.formatNumber(1000 * quantum / rate, 2)).arg(Commons.I18n.formatNumber(live.errors))
        : strings.t("idle")

    Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

    /** Let the shell dismiss the popup on outside clicks. */
    function close() { popupOpen = false }

    /** Format common fractional kHz rates without trailing zeros. */
    function khz(hz: int): string {
        return Commons.I18n.formatNumber(hz / 1000, hz % 1000 ? 1 : 0)
    }

    /** Serialize writes and let the metadata stream confirm the selection. */
    function applyPreset(key: string, value: int) {
        if (!online || writer.running) return
        writer.command = Clock.command(key, value)
        failed = false
        console.info(JSON.stringify({event: "pipewire.change", key, value}))
        writer.running = true
    }

    Process {
        id: writer
        onExited: (code, status) => {
            root.failed = code !== 0 || status !== 0
            if (root.failed) console.error(JSON.stringify({event: "pipewire.write_failed", code, status}))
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
            root.close()
            console.error(JSON.stringify({event: "pipewire.metadata_exit", code}))
        }
    }

    Process {
        id: monitor
        command: ["stdbuf", "-oL", "pw-top", "-b"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                // Publish whole snapshots so a follower never flashes on the bar.
                if (/^S\s+ID\s+QUANT/.test(line)) {
                    root.live = root.frame
                    root.frame = {priority: 0, errors: 0}
                } else {
                    Clock.collect(root.frame, line)
                }
            }
        }
        onExited: code => {
            root.live = {}
            root.frame = {priority: 0, errors: 0}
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
        tooltipText: root.online ? "PipeWire · " + root.stats : strings.t("offline")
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
                enabled: !writer.running
                text: !modelData ? strings.t("auto") : choices.keyName === "force-rate"
                    ? root.khz(modelData) : Commons.I18n.formatNumber(modelData)
                onClicked: root.applyPreset(choices.keyName, modelData)
            }
        }
    }

    PopupCard {
        id: popup
        anchorItem: root
        bar: root.bar
        owner: root
        open: root.popupOpen
        contentWidth: popup.fittedContentWidth(Style.space(340))
        contentHeight: popup.fittedContentHeight(column.implicitHeight)
        Column {
            id: column
            width: parent.width
            spacing: Style.space(8)
            Label { text: "PipeWire · " + Commons.I18n.formatNumber(root.quantum) + " / " + root.khz(root.rate) + " kHz"; font.bold: true }
            Label { text: root.stats }
            Label { text: strings.t("buffer"); font.bold: true }
            Choices { keyName: "force-quantum"; options: Clock.buffers }
            Label { text: strings.t("rate"); font.bold: true }
            Choices { keyName: "force-rate"; options: Clock.rates }
            Label { visible: root.failed; text: strings.t("failed") }
        }
    }
}
