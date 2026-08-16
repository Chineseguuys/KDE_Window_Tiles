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
    readonly property int cellSize: plasmoidRoot ? plasmoidRoot.cellSize : 88
    readonly property int gap: plasmoidRoot ? plasmoidRoot.gap : 6
    readonly property int cols: plasmoidRoot ? plasmoidRoot.columns : 3

    // A group header reserves a THIN strip instead of a full cell row, so the
    // header text hugs the tiles right below/above it. Rows without a header
    // stay full height — the board uses variable row heights.
    readonly property int headerRowHeight: Math.round(Kirigami.Units.gridUnit * 1.6)

    // ── Variable-height board geometry ────────────────────────────────────
    function rowHeightPx(row) {
        if (plasmoidRoot) {
            for (var i = 0; i < plasmoidRoot.groups.count; ++i) {
                var g = plasmoidRoot.groups.get(i)
                if (g.cellY === row)
                    return headerRowHeight
            }
        }
        return cellSize
    }

    // Pixel Y offset of a board row (sum of the rows above it).
    function rowTopPx(row) {
        var y = 0
        var rows = plasmoidRoot ? plasmoidRoot.gridRows : 0
        for (var r = 0; r < Math.min(row, rows); ++r)
            y += rowHeightPx(r) + gap
        return y
    }

    // Inverse mapping: the board row containing pixel y.
    function rowAtY(y) {
        var acc = 0
        var rows = plasmoidRoot ? plasmoidRoot.gridRows : 0
        for (var r = 0; r < rows; ++r) {
            var h = rowHeightPx(r)
            if (y < acc + h)
                return r
            acc += h + gap
        }
        return Math.max(0, rows - 1)
    }

    readonly property int gridWidth: cols * cellSize + (cols - 1) * gap
    readonly property int gridHeight: Math.max(cellSize,
        rowTopPx(plasmoidRoot ? plasmoidRoot.gridRows : 0) - gap)
    // Preferred initial viewport: at most 6×6 cells. Larger boards still
    // scroll, but gridScroll fills the popup height/width, so a taller or
    // wider popup reveals more rows/columns instead of clipping them.
    readonly property int maxGridWidth: cellSize * 6 + gap * 5
    readonly property int maxGridHeight: cellSize * 6 + gap * 5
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
            // overlap (occupancy normally prevents that). Headers are thin
            // strips: rowTopPx() accounts for compressed header rows.
            Repeater {
                model: plasmoidRoot.groups
                delegate: GroupLabel {
                    x: model.cellX * (cellSize + gap)
                    y: tilePopup.rowTopPx(model.cellY)
                    width: model.cellW * cellSize + (model.cellW - 1) * gap
                    height: tilePopup.headerRowHeight
                    groupIndex: index
                    popup: tilePopup
                }
            }

            Repeater {
                model: plasmoidRoot.tiles
                delegate: Tile {
                    x: model.cellX * (cellSize + gap)
                    y: tilePopup.rowTopPx(model.cellY)
                    width: model.cellW * cellSize + (model.cellW - 1) * gap
                    height: model.cellH * cellSize + (model.cellH - 1) * gap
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

        PlasmaComponents.MenuItem {
            text: {
                if (tileMenu.targetIndex >= 0 && plasmoidRoot
                        && tileMenu.targetIndex < plasmoidRoot.tiles.count
                        && plasmoidRoot.tiles.get(tileMenu.targetIndex).size === "medium")
                    return "调整为标准大小"
                return "调整为中等大小"
            }
            icon.name: "zoom-fit-best"
            onTriggered: {
                if (tileMenu.targetIndex >= 0)
                    plasmoidRoot.toggleTileSize(tileMenu.targetIndex)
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
        var step = cellSize + gap
        var col = Math.max(0, Math.min(Math.floor(dragProxy.x / step), cols - d.w))
        var row = Math.max(0, Math.min(rowAtY(dragProxy.y), (plasmoidRoot.gridRows || 1) - d.h))
        dropIndicator.x = col * step
        dropIndicator.y = rowTopPx(row)
        dropIndicator.width = d.w * cellSize + (d.w - 1) * gap
        dropIndicator.height = dragIsGroup ? headerRowHeight
                                           : d.h * cellSize + (d.h - 1) * gap
        dropOk = dragIsGroup
            ? plasmoidRoot.isCellFreeForGroup(col, row, d.w, d.h, dragIndex)
            : plasmoidRoot.isCellFreeForTile(col, row, d.w, d.h, dragIndex)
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
        var step = cellSize + gap
        var col = Math.floor((gridPos.x - dragProxy.width / 2) / step)
        var row = rowAtY(gridPos.y - dragProxy.height / 2)
        col = Math.max(0, Math.min(col, cols - wCells))
        row = Math.max(0, Math.min(row, (plasmoidRoot.gridRows || 1) - hCells))
        dragProxy.x = col * step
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
        var step = cellSize + gap
        var col = Math.floor(dragProxy.x / step)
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
        tileMenu.targetIndex = index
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
        plasmoidRoot.addTile(appId, name, icon || "", "small")
        showPicker = false
    }
}
