pragma ComponentBehavior: Bound

// Every bar option that has no hand-written row, one row per option, merged across the shells that have it.
// Sections follow the option's own nesting (scrollActions, popouts, workspaces ...), so the page stays scannable
// and the name in each row is the real thing you would otherwise edit in the JSON.
// Numbers only appear when MergedOptions knows the true range; the rest are named in the note, not given a slider.
import QtQuick
import qs.services as Cae
import "schema.js" as S

Column {
    id: root

    width: parent ? parent.width : 0
    spacing: 10

    // paths the curated rows already offer, so nothing appears twice
    readonly property var covered: {
        const out = [];
        for (let g = 0; g < S.groups.length; g++) {
            const group = S.groups[g];
            if (group.page !== "bar")
                continue;
            for (let i = 0; i < group.items.length; i++) {
                const item = group.items[i];
                if (item.targets) {
                    for (let t = 0; t < item.targets.length; t++)
                        out.push(item.targets[t].store + ":" + item.targets[t].key);
                } else if (item.key) {
                    out.push((group.store || "aether") + ":" + item.key);
                }
            }
        }
        return out;
    }

    // the generated list is by section
    readonly property var sections: {
        const seen = [];
        const rows = Cae.MergedOptions.rows;
        for (let i = 0; i < rows.length; i++) {
            const s = Cae.MergedOptions.section(rows[i].path);
            if (seen.indexOf(s) < 0)
                seen.push(s);
        }
        return seen;
    }

    Binding {
        target: Cae.MergedOptions
        property: "exclude"
        value: root.covered
    }

    SectionTitle {
        text: "Every other bar option"
        sub: "Generated from the bar files themselves, merged by name: a row writes every bar that has that option. Switches and sliders only - a slider appears only where its real range is known."
    }

    T {   // honesty about what is missing, instead of a slider over a made-up range
        visible: Cae.MergedOptions.skippedNumbers.length > 0
        width: root.width
        text: Cae.MergedOptions.skippedNumbers.length + " number" + (Cae.MergedOptions.skippedNumbers.length === 1 ? " has" : "s have")
            + " no known range (" + Cae.MergedOptions.skippedNumbers.join(", ") + "), so it gets no slider - it is an index or a version, and it stays in the JSON below. Text values and lists stay there too."
        color: M3.inkDim
        font.pixelSize: 12
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: root.sections

        Column {
            id: sec

            required property string modelData

            width: root.width
            spacing: 10

            T {
                text: sec.modelData
                font.pixelSize: 12
                font.weight: Font.Medium
                color: M3.inkDim
            }

            Repeater {
                model: Cae.MergedOptions.rows.filter(r => Cae.MergedOptions.section(r.path) === sec.modelData)

                Item {
                    id: rowItem

                    required property var modelData

                    readonly property var row: modelData
                    readonly property var b: Cae.MergedOptions.boundsFor(rowItem.row.path)

                    width: sec.width
                    height: Math.max(boolRow.visible ? boolRow.height : 0, sliderRow.visible ? sliderRow.height : 0)

                    readonly property var current: {
                        for (let i = 0; i < rowItem.row.stores.length; i++) {
                            const v = Cae.BarFiles.read(rowItem.row.stores[i], rowItem.row.path);
                            if (v !== undefined)
                                return v;
                        }
                        return undefined;
                    }

                    ToggleRow {
                        id: boolRow

                        visible: rowItem.row.kind === "bool"
                        width: parent.width
                        label: Cae.MergedOptions.label(rowItem.row.path)
                        desc: rowItem.row.path + "  ·  " + Cae.MergedOptions.where(rowItem.row)
                        checked: rowItem.current === true
                        onToggled: v => Cae.MergedOptions.write(rowItem.row, v)
                    }

                    SliderRow {
                        id: sliderRow

                        visible: rowItem.row.kind === "number" && rowItem.b !== null
                        width: parent.width
                        label: Cae.MergedOptions.label(rowItem.row.path)
                        desc: rowItem.row.path + "  ·  " + Cae.MergedOptions.where(rowItem.row)
                        from: rowItem.b ? rowItem.b.from : 0
                        to: rowItem.b ? rowItem.b.to : 1
                        step: rowItem.b ? rowItem.b.step : 1
                        decimals: rowItem.b ? rowItem.b.decimals : 0
                        unit: rowItem.b ? rowItem.b.unit : ""
                        value: Number(rowItem.current)
                        onCommitted: v => Cae.MergedOptions.write(rowItem.row, v)
                    }
                }
            }
        }
    }
}
