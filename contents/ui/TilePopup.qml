/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * TilePopup — the drop-down popup shown when the panel button is clicked.
 *   - Header with the "add tile" action.
 *   - A scrollable, custom-packed tile grid (3 columns, medium tiles span 2×2).
 *   - A floating "ghost" that follows the cursor during a long-press drag.
 *   - A right-click context menu for resize / remove.
 *   - Hosts AppPicker as a full-cover overlay.
 */

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Item {
    // NOTE: do NOT name this id "popup" — it collides with the `popup`
    // property on Tile/AppPicker, and inside a Repeater delegate the binding
    // `popup: popup` would resolve to the delegate's own (null) property.
    id: tilePopup

    property var plasmoidRoot: null

    property int dragIndex: -1
    property bool dragIsGroup: false
    property Item draggingTile: null
    property bool showPicker: false
    property bool dropOk: false

    // Exposed so Tile.qml can map drag coordinates into the grid space.
    property alias gridArea: gridArea

    readonly property int pad: Kirigami.Units.mediumSpacing
    readonly property int headerHeight: Math.round(Kirigami.Units.gridUnit * 2)
    readonly property int colUnit: plasmoidRoot ? plasmoidRoot.colUnit : 44
    readonly property int gap: plasmoidRoot ? plasmoidRoot.gap : 6
    readonly property int cols: plasmoidRoot ? plasmoidRoot.gridColumns : 6

    // Vertical grid unit: one text-label height. The board is a uniform
    // rowUnit grid in the vertical direction; horizontal spacing keeps gap.
    readonly property int rowUnit: plasmoidRoot ? plasmoidRoot.rowUnit : Math.round(Kirigami.Units.gridUnit * 1.6)

    // Pixel Y offset of a board row (rows are rowUnit tall, no vertical gap).
    function rowTopPx(row) {
        return row * rowUnit
    }

    // Inverse mapping: the board row containing pixel y.
    function rowAtY(y) {
        return Math.max(0, Math.floor(y / rowUnit))
    }

    readonly property int gridWidth: cols * colUnit + (cols - 1) * gap
    readonly property int gridHeight: Math.max(colUnit * 2,
        (plasmoidRoot ? plasmoidRoot.gridRows : 0) * rowUnit)
    // Preferred initial viewport: at most 6×6 standard tiles. Larger boards
    // still scroll, but gridScroll fills the popup height/width.
    readonly property int maxGridWidth: colUnit * 12
    readonly property int maxGridHeight: rowUnit * 24
    readonly property int viewGridWidth: Math.min(gridWidth, maxGridWidth)
    readonly property int viewGridHeight: Math.min(gridHeight, maxGridHeight)

    readonly property int contentW: viewGridWidth + 2 * pad
    readonly property int contentH: headerHeight + pad + viewGridHeight + pad

    // Explicit size + Layout hints so Plasma sizes the popup correctly.
    width: contentW
    height: contentH
    implicitWidth: contentW
    implicitHeight: contentH
    Layout.preferredWidth: contentW
    Layout.preferredHeight: contentH
    Layout.minimumWidth: contentW
    Layout.minimumHeight: contentH

    // ── Header ───────────────────────────────────────────────────────────
    RowLayout {
        id: header
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: pad
            rightMargin: pad
        }
        height: headerHeight

        PlasmaComponents.Label {
            text: "磁贴"
            font.weight: Font.Bold
            Layout.alignment: Qt.AlignVCenter
        }

        Item { Layout.fillWidth: true }

        PlasmaComponents.Button {
            text: "添加分组"
            icon.name: "view-list-text"
            onClicked: {
                if (plasmoidRoot)
                    plasmoidRoot.addGroup()
            }
        }

        PlasmaComponents.Button {
            text: "添加磁贴"
            icon.name: "list-add"
            onClicked: {
                showPicker = true
                if (appPicker.searchField)
                    appPicker.searchField.text = ""
            }
        }
    }

    // ── Scrollable tile grid ─────────────────────────────────────────────
    Flickable {
        id: gridScroll
        anchors {
            top: header.bottom
            topMargin: pad
            left: parent.left
            right: parent.right
            leftMargin: pad
            rightMargin: pad
            bottom: parent.bottom
            bottomMargin: pad
        }
        contentWidth: gridWidth
        contentHeight: gridHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Item {
            id: gridArea
            width: gridWidth
            height: gridHeight

            // Group headers first, so tiles stack above them if they ever
            // overlap (occupancy normally prevents that). Headers are one
            // rowUnit tall; tiles span 4 or 8 rowUnit rows.
            Repeater {
                model: plasmoidRoot.groups
                delegate: GroupLabel {
                    x: model.cellX * (colUnit + gap)
                    y: tilePopup.rowTopPx(model.cellY)
                    width: model.cellW * colUnit + (model.cellW - 1) * gap
                    height: tilePopup.rowUnit
                    groupIndex: index
                    popup: tilePopup
                }
            }

            Repeater {
                model: plasmoidRoot.tiles
                delegate: Tile {
                    x: model.cellX * (colUnit + gap)
                    y: tilePopup.rowTopPx(model.cellY)
                    width: model.cellW * colUnit + (model.cellW - 1) * gap
                    height: model.cellH * rowUnit
                    tileIndex: index
                    popup: tilePopup
                }
            }

            // Floating ghost that follows the cursor while dragging.
            Rectangle {
                id: dragProxy
                z: 100
                visible: false
                radius: 6
                opacity: 0.85
                color: Qt.rgba(Kirigami.Theme.highlightColor.r,
                                Kirigami.Theme.highlightColor.g,
                                Kirigami.Theme.highlightColor.b, 0.35)
                border.width: 1
                border.color: Kirigami.Theme.highlightColor

                Kirigami.Icon {
                    id: dragProxyIcon
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height) * 0.55
                    height: width
                    source: ""
                }

                // Shown instead of the icon while dragging a group header.
                PlasmaComponents.Label {
                    id: dragProxyText
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        leftMargin: 6
                        rightMargin: 6
                    }
                    visible: false
                    text: ""
                    color: Kirigami.Theme.textColor
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }

            // Drop-target outline: green when the snapped cell is free,
            // red when occupied (the drop will be rejected).
            Rectangle {
                id: dropIndicator
                z: 99
                visible: dragProxy.visible
                radius: 6
                color: "transparent"
                border.width: 2
                border.color: dropOk ? Kirigami.Theme.positiveTextColor
                                     : Kirigami.Theme.negativeTextColor
            }
        }
    }

    // ── Empty-state hint ─────────────────────────────────────────────────
    PlasmaComponents.Label {
        visible: plasmoidRoot && plasmoidRoot.tiles.count === 0
        anchors.centerIn: gridScroll
        width: gridScroll.width
        text: "点击“添加磁贴”\n把常用应用放到这里"
        horizontalAlignment: Text.AlignHCenter
        opacity: 0.6
        wrapMode: Text.WordWrap
    }

    // ── Right-click context menu ─────────────────────────────────────────
    PlasmaComponents.Menu {
        id: tileMenu
        property int targetIndex: -1

        function sizeLabel(size) {
            if (size === "small")
                return "调整为小尺寸"
            if (size === "medium")
                return "调整为中等大小"
            if (size === "standard")
                return "调整为标准大小"
            return ""
        }
        function sizeIcon(size) {
            if (size === "small")
                return "zoom-out"
            if (size === "medium")
                return "zoom-in"
            return "zoom-fit-best"
        }

        // Both other sizes, populated by openTileMenu() before showing.
        PlasmaComponents.MenuItem {
            id: sizeMenuItemA
            property string targetSize: ""
            text: tileMenu.sizeLabel(targetSize)
            icon.name: tileMenu.sizeIcon(targetSize)
            visible: targetSize !== ""
            onTriggered: {
                if (tileMenu.targetIndex >= 0 && targetSize !== "")
                    plasmoidRoot.setTileSize(tileMenu.targetIndex, targetSize)
                tileMenu.targetIndex = -1
            }
        }

        PlasmaComponents.MenuItem {
            id: sizeMenuItemB
            property string targetSize: ""
            text: tileMenu.sizeLabel(targetSize)
            icon.name: tileMenu.sizeIcon(targetSize)
            visible: targetSize !== ""
            onTriggered: {
                if (tileMenu.targetIndex >= 0 && targetSize !== "")
                    plasmoidRoot.setTileSize(tileMenu.targetIndex, targetSize)
                tileMenu.targetIndex = -1
            }
        }

        PlasmaComponents.MenuItem {
            text: "移除磁贴"
            icon.name: "edit-delete"
            onTriggered: {
                if (tileMenu.targetIndex >= 0)
                    plasmoidRoot.removeTile(tileMenu.targetIndex)
                tileMenu.targetIndex = -1
            }
        }
    }

    // ── App picker overlay ───────────────────────────────────────────────
    AppPicker {
        id: appPicker
        anchors.fill: parent
        z: 90
        visible: tilePopup.showPicker
        popup: tilePopup
    }

    // ── Drag / drop helpers (called from Tile.qml / GroupLabel.qml) ───────
    // The ghost snaps to board cells while dragging; the drop indicator
    // marks the snapped footprint (green = free, red = occupied).

    // Footprint (in cells) of whatever is currently being dragged.
    function dragCellSize() {
        if (dragIsGroup && plasmoidRoot && dragIndex >= 0
                && dragIndex < plasmoidRoot.groups.count)
            return { w: plasmoidRoot.groups.get(dragIndex).cellW,
                     h: plasmoidRoot.groups.get(dragIndex).cellH }
        if (!dragIsGroup && plasmoidRoot && dragIndex >= 0
                && dragIndex < plasmoidRoot.tiles.count)
            return { w: plasmoidRoot.tiles.get(dragIndex).cellW,
                     h: plasmoidRoot.tiles.get(dragIndex).cellH }
        return { w: 1, h: 1 }
    }

    function updateDragIndicator() {
        if (!dragProxy.visible || dragIndex < 0)
            return
        var d = dragCellSize()
        var stepX = colUnit + gap
        var col = Math.max(0, Math.min(Math.floor(dragProxy.x / stepX), cols - d.w))
        var row = Math.max(0, Math.min(rowAtY(dragProxy.y), (plasmoidRoot.gridRows || 1) - d.h))
        dropIndicator.x = col * stepX
        dropIndicator.y = rowTopPx(row)
        dropIndicator.width = d.w * colUnit + (d.w - 1) * gap
        dropIndicator.height = dragIsGroup ? rowUnit : d.h * rowUnit
        dropOk = dragIsGroup
            ? plasmoidRoot.isCellFree(col, row, d.w, d.h, -1, dragIndex)
            : plasmoidRoot.isCellFree(col, row, d.w, d.h, dragIndex, -1)
    }

    function startDrag(index, tileItem, gridPos) {
        dragIndex = index
        dragIsGroup = false
        draggingTile = tileItem
        var t = plasmoidRoot.tiles.get(index)
        dragProxy.width = tileItem.width
        dragProxy.height = tileItem.height
        dragProxyIcon.source = t.icon
        dragProxyIcon.visible = true
        dragProxyText.visible = false
        // Let the ghost reuse the tile's extracted icon colour when available.
        if (tileItem.tileColor !== undefined && tileItem.tileColor.a > 0) {
            dragProxy.color = Qt.rgba(tileItem.tileColor.r, tileItem.tileColor.g, tileItem.tileColor.b, 0.6)
            dragProxy.border.color = Qt.rgba(tileItem.tileColor.r, tileItem.tileColor.g, tileItem.tileColor.b, 1)
        } else {
            dragProxy.color = Qt.rgba(Kirigami.Theme.highlightColor.r,
                                      Kirigami.Theme.highlightColor.g,
                                      Kirigami.Theme.highlightColor.b, 0.35)
            dragProxy.border.color = Kirigami.Theme.highlightColor
        }
        dragProxy.visible = true
        snapGhostToCursor(gridPos, t.cellW, t.cellH)
        tileItem.opacity = 0.35
        updateDragIndicator()
        // Stop the Flickable from stealing the mouse grab while we drag;
        // otherwise the MouseArea gets `canceled` and never sees the move.
        gridScroll.interactive = false
    }

    function startGroupDrag(index, groupItem, gridPos) {
        dragIndex = index
        dragIsGroup = true
        draggingTile = groupItem
        var g = plasmoidRoot.groups.get(index)
        dragProxy.width = groupItem.width
        dragProxy.height = groupItem.height
        dragProxyIcon.visible = false
        dragProxyText.text = g.name
        dragProxyText.visible = true
        dragProxy.color = Qt.rgba(Kirigami.Theme.textColor.r,
                                  Kirigami.Theme.textColor.g,
                                  Kirigami.Theme.textColor.b, 0.16)
        dragProxy.border.color = Kirigami.Theme.highlightColor
        dragProxy.visible = true
        snapGhostToCursor(gridPos, g.cellW, g.cellH)
        groupItem.opacity = 0.35
        updateDragIndicator()
        gridScroll.interactive = false
    }

    function snapGhostToCursor(gridPos, wCells, hCells) {
        var stepX = colUnit + gap
        var col = Math.floor((gridPos.x - dragProxy.width / 2) / stepX)
        var row = rowAtY(gridPos.y - dragProxy.height / 2)
        col = Math.max(0, Math.min(col, cols - wCells))
        row = Math.max(0, Math.min(row, (plasmoidRoot.gridRows || 1) - hCells))
        dragProxy.x = col * stepX
        dragProxy.y = rowTopPx(row)
    }

    function moveDrag(gridPos) {
        if (!dragProxy.visible || dragIndex < 0)
            return
        var d = dragCellSize()
        snapGhostToCursor(gridPos, d.w, d.h)
        updateDragIndicator()
    }

    function endDrag(gridPos) {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        var stepX = colUnit + gap
        var col = Math.floor(dragProxy.x / stepX)
        var row = rowAtY(dragProxy.y)
        dragProxy.visible = false
        dragProxyText.visible = false
        dragProxyIcon.visible = true
        dropIndicator.visible = false
        var from = dragIndex
        var wasGroup = dragIsGroup
        draggingTile = null
        dragIndex = -1
        dragIsGroup = false
        if (from >= 0) {
            if (wasGroup)
                plasmoidRoot.placeGroup(from, col, row)
            else
                plasmoidRoot.placeTile(from, col, row)
        }
    }

    function cancelDrag() {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        dragProxy.visible = false
        dragProxyText.visible = false
        dragProxyIcon.visible = true
        dropIndicator.visible = false
        draggingTile = null
        dragIndex = -1
        dragIsGroup = false
    }

    // ── Tile actions (forward to the model) ──────────────────────────────
    function launchTile(index) {
        plasmoidRoot.launchTile(index)
    }

    function toggleTileSize(index) {
        plasmoidRoot.toggleTileSize(index)
    }

    function removeTile(index) {
        plasmoidRoot.removeTile(index)
    }

    function openTileMenu(index) {
        if (index < 0 || !plasmoidRoot || index >= plasmoidRoot.tiles.count)
            return
        tileMenu.targetIndex = index
        var current = plasmoidRoot.tiles.get(index).size
        // The two other sizes, in a stable order.
        var targets = []
        var all = ["small", "standard", "medium"]
        for (var i = 0; i < all.length; ++i) {
            if (all[i] !== current)
                targets.push(all[i])
        }
        sizeMenuItemA.targetSize = targets[0]
        sizeMenuItemB.targetSize = targets[1]
        tileMenu.popup()
    }

    // ── Group actions (forward to the model) ─────────────────────────────
    function addGroup() {
        plasmoidRoot.addGroup()
    }

    function renameGroup(index, name) {
        plasmoidRoot.renameGroup(index, name)
    }

    function removeGroup(index) {
        plasmoidRoot.removeGroup(index)
    }

    // ── App picker action ────────────────────────────────────────────────
    function pickApp(appId, name, icon) {
        if (plasmoidRoot.addTile(appId, name, icon || "", "standard"))
            showPicker = false
    }
}
