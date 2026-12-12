// Dashboard: Aether's own (home, media, lyrics, walls, system) and Caelestia's, whose tabs are a list you can
// add to. A tab of your own is one QML file in ~/.config/caelestia/user/dashboard - the three below write them.
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services as Cae
import qs.modules.aetherbar as AB
import qs.utils

Column {
    id: page

    readonly property var rice: Cae.RiceFile
    readonly property string dir: `${Cae.UserExt.dir}/dashboard`
    readonly property var mine: Cae.UserExt.dashboardNames || []

    readonly property string fastfetch: "// Fastfetch: a terminal card in Caelestia's dashboard that prints your system summary when you open the tab.\n"
        + "// Edit it freely - saving reloads the tab.\n"
        + "import QtQuick\n"
        + "import qs.modules.userpanel.kit\n\n"
        + "Console {\n"
        + "    width: 720\n"
        + "    height: 440\n"
        + "    shell: \"pwsh\"\n"
        + "    welcome: \"fastfetch - not installed? winget install fastfetch\"\n"
        + "    Component.onCompleted: run(\"fastfetch\")\n"
        + "}\n"

    readonly property string terminal: "// A terminal in the dashboard. Type a command, Enter runs it; `cd` moves folder.\n"
        + "import QtQuick\n"
        + "import qs.modules.userpanel.kit\n\n"
        + "Console {\n"
        + "    width: 720\n"
        + "    height: 440\n"
        + "    shell: \"pwsh\"\n"
        + "    welcome: \"A small terminal - for ssh, vim or anything full-screen, run wt.exe\"\n"
        + "}\n"

    readonly property string picture: "// A picture in the dashboard. Point source at any image or video file you like.\n"
        + "import QtQuick\n"
        + "import qs.modules.userpanel.kit\n\n"
        + "Item {\n"
        + "    width: 720\n"
        + "    height: 440\n\n"
        + "    Video {\n"
        + "        anchors.fill: parent\n"
        + "        source: \"~/Pictures/Wallpapers/wallhaven-8xxor1.jpg\"\n"
        + "    }\n"
        + "}\n"

    function exists(n: string): bool {
        return page.mine.indexOf(n) >= 0;
    }

    function openCaelestia(): void {
        Cae.ShellState.caeDashAsked = true;
        Cae.ShellState.forActive().dashboard = true;
    }

    width: parent ? parent.width : 900
    spacing: 16

    // blockLoading: nothing is written until a button is pressed - opening this page must not add three tabs
    // behind your back. The path is already set, so setText() is what writes the file.
    FileView {
        id: fastfetchFile
        path: `${page.dir}/Fastfetch.qml`
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: terminalFile
        path: `${page.dir}/Terminal.qml`
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: pictureFile
        path: `${page.dir}/Picture.qml`
        blockLoading: true
        printErrors: false
    }

    function addTab(which: string): void {
        if (which === "Fastfetch") fastfetchFile.setText(page.fastfetch);
        else if (which === "Terminal") terminalFile.setText(page.terminal);
        else pictureFile.setText(page.picture);
        Cae.UserExt.rescan();
    }

    // turning a tab off renames its file with a leading _, which Aether ignores - nothing is deleted
    Process {
        id: offProc
        property string src: ""
        property string dst: ""
        command: ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
            "Rename-Item -LiteralPath $args[0] -NewName $args[1] -ErrorAction Stop", src, dst]
        onExited: Cae.UserExt.rescan()
    }

    function turnOff(n: string): void {
        offProc.src = `${page.dir}/${n}.qml`;
        offProc.dst = `_${n}.qml`;
        offProc.running = true;
    }

    // ── Aether's dashboard ──
    RiceSect {
        title: "AETHER'S DASHBOARD"
        sub: "Opens from the Aether logo, the clock or the song on the bar: home, media, lyrics, wallpapers and system in one card."

        Rectangle {
            width: parent.width
            height: 60
            radius: M3.rM
            color: M3.surfaceC
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 190
                    spacing: 2
                    T { text: "Five tabs, one card"; font.pixelSize: 14; font.weight: Font.Medium }
                    T { text: "Home (weather, media, calendar), Music, Lyrics, Wallpapers, System."; font.pixelSize: 12; color: M3.inkDim; elide: Text.ElideRight; width: parent.width }
                }
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Open it"
                    sym: "space_dashboard"
                    primary: true
                    onClicked: AB.AetherBarConfig.toggleDash("home")
                }
            }
        }
    }

    // ── Caelestia's dashboard ──
    RiceSect {
        title: "CAELESTIA'S DASHBOARD"
        sub: "Super+A, or the bar's dashboard tab. Pick the cards it shows; anything you switch off is simply not there."

        ToggleRow {
            label: "Clock and date"
            desc: "The big clock card, with the calendar page under it."
            checked: Config.dashboard.showDashboard === true
            onToggled: function(v) { page.rice.setNow("caelestia.dashboard.showDashboard", v) }
        }
        ToggleRow {
            label: "Seconds on the clock"
            desc: "Ticks every second instead of every minute - a little busier, a little more alive."
            checked: Config.dashboard.showClockSeconds === true
            onToggled: function(v) { page.rice.setNow("caelestia.dashboard.showClockSeconds", v) }
        }
        ToggleRow {
            label: "What is playing"
            desc: "Cover art and controls for the current song or video."
            checked: Config.dashboard.showMedia === true
            onToggled: function(v) { page.rice.setNow("caelestia.dashboard.showMedia", v) }
        }
        ToggleRow {
            label: "Performance"
            desc: "CPU, memory, disk and network, with a graph each."
            checked: Config.dashboard.showPerformance === true
            onToggled: function(v) { page.rice.setNow("caelestia.dashboard.showPerformance", v) }
        }
        ToggleRow {
            label: "Weather"
            desc: "Today and the next few days for the place you set."
            checked: Config.dashboard.showWeather === true
            onToggled: function(v) { page.rice.setNow("caelestia.dashboard.showWeather", v) }
        }

        Btn {
            text: "Open it now"
            sym: "open_in_new"
            onClicked: page.openCaelestia()
        }
    }

    // ── tabs of your own ──
    RiceSect {
        title: "TABS OF YOUR OWN"
        sub: "Each of these writes one file into ~/.config/caelestia/user/dashboard - edit it, or drop your own QML there, and it becomes a tab."

        Rectangle {
            width: parent.width
            height: 66
            radius: M3.rM
            color: M3.surfaceC
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "terminal"; size: 20; color: M3.primary }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 180
                    spacing: 2
                    T { text: "A terminal showing fastfetch"; font.pixelSize: 14; font.weight: Font.Medium }
                    T { text: "Your system summary, drawn as a card. Needs fastfetch (winget install fastfetch)."; font.pixelSize: 12; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                }
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.exists("Fastfetch") ? "Added" : "Add it"
                    sym: page.exists("Fastfetch") ? "check" : "add"
                    variant: page.exists("Fastfetch") ? "outlined" : "filled"
                    enabled: !page.exists("Fastfetch")
                    onClicked: page.addTab("Fastfetch")
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 66
            radius: M3.rM
            color: M3.surfaceC
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "code"; size: 20; color: M3.primary }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 180
                    spacing: 2
                    T { text: "A terminal"; font.pixelSize: 14; font.weight: Font.Medium }
                    T { text: "A command line inside the dashboard; each line runs on its own."; font.pixelSize: 12; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                }
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.exists("Terminal") ? "Added" : "Add it"
                    sym: page.exists("Terminal") ? "check" : "add"
                    variant: page.exists("Terminal") ? "outlined" : "filled"
                    enabled: !page.exists("Terminal")
                    onClicked: page.addTab("Terminal")
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 66
            radius: M3.rM
            color: M3.surfaceC
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "image"; size: 20; color: M3.primary }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 180
                    spacing: 2
                    T { text: "A picture or a looping video"; font.pixelSize: 14; font.weight: Font.Medium }
                    T { text: "Then edit the one line that points at your file."; font.pixelSize: 12; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                }
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.exists("Picture") ? "Added" : "Add it"
                    sym: page.exists("Picture") ? "check" : "add"
                    variant: page.exists("Picture") ? "outlined" : "filled"
                    enabled: !page.exists("Picture")
                    onClicked: page.addTab("Picture")
                }
            }
        }

        Repeater {
            model: page.mine

            Rectangle {
                id: trow
                required property string modelData
                width: parent.width
                height: 52
                radius: M3.rM
                color: tHover.hovered ? M3.surfaceHigh : M3.surfaceC
                HoverHandler { id: tHover }
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "tab"; size: 16; color: M3.inkDim }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 120
                        spacing: 1
                        T { text: trow.modelData; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; width: parent.width }
                        T { text: "Shows in Caelestia's dashboard, last tab"; font.pixelSize: 11; color: M3.inkDim }
                    }
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Turn off"
                        variant: "text"
                        onClicked: page.turnOff(trow.modelData)
                    }
                }
            }
        }

        T {
            visible: page.mine.length === 0
            text: "No tabs of your own yet."
            font.pixelSize: 12
            color: M3.inkDim
        }
    }
}
