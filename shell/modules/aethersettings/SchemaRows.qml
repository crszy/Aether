pragma ComponentBehavior: Bound

// Turns modules/aethersettings/schema.js into real rows: a name, a line of explanation, and the right control
// (switch, segments, slider). Values are read and written through WinSettings.keyValue/setKey, which is the same
// path `qs ipc call windows set <key> <value>` takes, so the rows never disagree with the file or with IPC.
import QtQuick
import qs.services as Cae
import "schema.js" as S

Column {
    id: root

    // which page's groups to show: a group with no page is shown everywhere
    property string page: ""

    width: parent ? parent.width : 0
    spacing: 10

    Repeater {
        model: S.groups.filter(g => !g.page || root.page === "" || g.page === root.page)

        Column {
            id: group

            required property var modelData

            width: root.width
            spacing: 10

            SectionTitle {
                text: group.modelData.name
                sub: group.modelData.sub || ""
            }

            Repeater {
                model: group.modelData.items

                Item {
                    id: rowItem

                    required property var modelData

                    readonly property string key: modelData.key || ""   // merged rows have targets, not a key
                    readonly property string kind: modelData.kind
                    readonly property string store: group.modelData.store || "aether"
                    readonly property var targets: modelData.targets || null

                    // a merged row shows the first bar that has the key, and writes all of them.
                    // a target can say negate:true when the shells spell the same idea backwards
                    // (Caelestia "persistent": true means it never hides; DSC "autohide": true means it hides).
                    readonly property var current: {
                        if (rowItem.targets) {
                            for (let i = 0; i < rowItem.targets.length; i++) {
                                let v = Cae.BarFiles.read(rowItem.targets[i].store, rowItem.targets[i].key);
                                if (v === undefined)
                                    continue;
                                if (rowItem.targets[i].negate)
                                    v = !v;
                                return v;
                            }
                            return undefined;
                        }
                        return rowItem.store === "aether" ? Cae.WinSettings.keyValue(rowItem.key) : Cae.BarFiles.read(rowItem.store, rowItem.key);
                    }

                    // one place that decides where a row writes: this shell's file, another shell's, or all of them
                    function put(value: var): void {
                        if (rowItem.targets) {
                            for (let i = 0; i < rowItem.targets.length; i++) {
                                const t = rowItem.targets[i];
                                Cae.BarFiles.write(t.store, t.key, t.negate ? !value : value);
                            }
                            return;
                        }
                        if (rowItem.store === "aether")
                            Cae.WinSettings.setKey(rowItem.key, value);
                        else
                            Cae.BarFiles.write(rowItem.store, rowItem.key, value);
                    }

                    width: group.width
                    height: Math.max(boolRow.visible ? boolRow.height : 0, enumRow.visible ? enumRow.height : 0, sliderRow.visible ? sliderRow.height : 0)



                    ToggleRow {
                        id: boolRow

                        visible: rowItem.kind === "bool"
                        width: parent.width
                        label: rowItem.modelData.label
                        desc: rowItem.modelData.desc || ""
                        checked: rowItem.current === true
                        onToggled: v => rowItem.put(v)
                    }

                    SegRow {
                        id: enumRow

                        visible: rowItem.kind === "enum"
                        width: parent.width
                        label: rowItem.modelData.label
                        desc: rowItem.modelData.desc || ""
                        options: rowItem.modelData.options
                        current: String(rowItem.current)
                        onChosen: v => rowItem.put(v)
                    }

                    SliderRow {
                        id: sliderRow

                        visible: rowItem.kind === "number"
                        width: parent.width
                        label: rowItem.modelData.label
                        desc: rowItem.modelData.desc || ""
                        // every row builds a SliderRow, even bool/enum ones that never show it, so these
                        // bindings must stay numeric: undefined here warned 156 times per page load
                        from: rowItem.modelData.from ?? 0
                        to: rowItem.modelData.to ?? 1
                        step: rowItem.modelData.step ?? 1
                        decimals: rowItem.modelData.decimals ?? 2
                        unit: rowItem.modelData.unit || ""
                        value: Number(rowItem.current)
                        onCommitted: v => rowItem.put(v)
                    }
                }
            }
        }
    }
}
