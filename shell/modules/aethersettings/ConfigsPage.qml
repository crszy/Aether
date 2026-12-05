pragma ComponentBehavior: Bound
// Quickshell configs: every shell here is a Quickshell config in ~/.config/quickshell/<name> (like `qs -c` on Linux):
// edit one (live reload), update one you got from a link (your edits are kept), run another one, or reset ours.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as Win
import qs.services as Cae

PageScroll {
    id: page

    property var win: null
    readonly property var list: StoreHub.configs()

    Component.onCompleted: StoreHub.configsTick++

    SectionTitle {
        text: "Your configs"
        sub: "Edits reload live. Updates never overwrite them: files you didn't touch get the new version, files you changed stay yours, and when both changed the new one lands next to yours as <file>.aether-new"
    }
    Repeater {
        model: page.list
        ActionRow {
            id: cfg
            required property string modelData
            readonly property bool isRunning: StoreHub.runningConfig === modelData || (modelData === "ryoku" && Cae.RyokuHost.wanted)
            readonly property bool ours: modelData === "aether" || modelData === "ryoku"
            property string reportText: ""
            readonly property int toMerge: {
                const m = /both changed (\d+)/.exec(reportText);
                return m ? parseInt(m[1]) : 0;
            }
            property bool confirmReset: false

            FileView {   // the last update's report (git clones have none: git pull is their update)
                path: { StoreHub.configsTick; const p = `${StoreHub.qsConfigDir}/${cfg.modelData}/.aether/last-update.txt`; return Win.FsUtils.classify(p) === "file" ? p : ""; }
                watchChanges: true
                onFileChanged: reload()
                onLoaded: cfg.reportText = text()
                onLoadFailed: cfg.reportText = ""
            }

            label: modelData + (isRunning ? "  ·  running" : "")
            desc: StoreHub.blurb(modelData) + (toMerge ? `\n${toMerge} file(s) changed by both you and an update - see the report (*.aether-new files)` : "")

            Btn {
                variant: "text"
                sym: "folder_open"
                text: "Edit"
                onClicked: Qt.openUrlExternally("file:///" + `${StoreHub.qsConfigDir}/${cfg.modelData}`)
            }
            Btn {
                visible: cfg.toMerge > 0
                primary: true
                sym: "merge"
                text: "Report"
                onClicked: Qt.openUrlExternally("file:///" + `${StoreHub.qsConfigDir}/${cfg.modelData}/.aether/last-update.txt`)
            }
            Btn {
                visible: !cfg.ours && StoreHub.hasSource(cfg.modelData) && !!StoreHub.launcher
                sym: StoreHub.updating === cfg.modelData ? "hourglass_top" : "update"
                text: "Update"
                onClicked: StoreHub.updateConfig(cfg.modelData)
            }
            Btn {
                visible: cfg.modelData !== "ryoku" && !cfg.isRunning && !!StoreHub.launcher
                sym: "play_arrow"
                text: "Run"
                onClicked: Quickshell.execDetached([StoreHub.launcher, "--config", cfg.modelData])
            }
            Btn {
                visible: cfg.ours && !!StoreHub.launcher
                variant: cfg.confirmReset ? "danger" : "tonal"
                sym: cfg.confirmReset ? "warning" : "restart_alt"
                text: cfg.confirmReset ? "Sure? Yours is kept as a backup" : "Reset"
                onClicked: {
                    if (!cfg.confirmReset) {
                        cfg.confirmReset = true;
                        return;
                    }
                    cfg.confirmReset = false;
                    Quickshell.execDetached([StoreHub.launcher, "--reset-config", cfg.modelData]);
                }
            }
        }
    }

    SectionTitle {
        text: "Get one"
        sub: "A config is code - only install ones you trust. Configs made for Linux may need porting to work on Windows"
    }
    ActionRow {
        label: "From a link"
        desc: StoreHub.installStatus || "A GitHub repo, a git link or a .zip of a Quickshell config (people share rices this way)"
        Field {
            id: linkField
            width: Math.min(300, page.width * 0.28)
            placeholder: "https://github.com/someone/their-rice"
            onAccepted: StoreHub.installConfig(text, nameField.text)
        }
        Field {
            id: nameField
            width: 130
            placeholder: "name (optional)"
            onAccepted: StoreHub.installConfig(linkField.text, text)
        }
        Btn {
            primary: true
            sym: StoreHub.installing ? "hourglass_top" : "download"
            text: StoreHub.installing ? "Getting it…" : "Install"
            onClicked: { Sfx.play("click"); StoreHub.installConfig(linkField.text, nameField.text); }
        }
    }
    ActionRow {
        label: "Add one by hand"
        desc: "Put its folder (with a shell.qml) in ~/.config/quickshell, then press Run. Copy aether to a new name to make your own Aether. Running another config stops Aether; run Caelestia.exe to come back"
        Btn {
            variant: "text"
            sym: "folder_open"
            text: "Open"
            onClicked: Qt.openUrlExternally("file:///" + StoreHub.qsConfigDir)
        }
        Btn {
            sym: "refresh"
            text: "Look again"
            onClicked: StoreHub.configsTick++
        }
    }
}
