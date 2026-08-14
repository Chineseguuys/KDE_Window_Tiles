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

    readonly property int gridWidth: cols * cellSize + (cols - 1) * gap
    readonly property int gridHeight: Math.max(1, (plasmoidRoot ? plasmoidRoot.gridRows : 0)) * (cellSize + gap) - gap
    // The popup shows at most 6×6 cells; larger boards scroll in both axes.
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
        }
        height: viewGridHeight
        contentWidth: gridWidth
        contentHeight: gridHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Item {
            id: gridArea
            width: gridWidth
            height: gridHeight

            Repeater {
                model: plasmoidRoot.tiles
                delegate: Tile {
                    x: model.cellX * (cellSize + gap)
                    y: model.cellY * (cellSize + gap)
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

    // ── Drag / drop helpers (called from Tile.qml) ───────────────────────
    // The ghost snaps to board cells while dragging; the drop indicator
    // marks the snapped footprint (green = free, red = occupied).
    function updateDragIndicator() {
        if (!dragProxy.visible || dragIndex < 0)
            return
        var t = plasmoidRoot.tiles.get(dragIndex)
        var step = cellSize + gap
        var col = Math.max(0, Math.min(Math.floor(dragProxy.x / step), cols - t.cellW))
        var row = Math.max(0, Math.min(Math.floor(dragProxy.y / step), (plasmoidRoot.gridRows || 1) - t.cellH))
        dropIndicator.x = col * step
        dropIndicator.y = row * step
        dropIndicator.width = t.cellW * cellSize + (t.cellW - 1) * gap
        dropIndicator.height = t.cellH * cellSize + (t.cellH - 1) * gap
        dropOk = plasmoidRoot.isCellFree(col, row, t.cellW, t.cellH, dragIndex)
    }

    function startDrag(index, tileItem, gridPos) {
        dragIndex = index
        draggingTile = tileItem
        var t = plasmoidRoot.tiles.get(index)
        dragProxy.width = tileItem.width
        dragProxy.height = tileItem.height
        dragProxyIcon.source = t.icon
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
        // Snap the ghost to the cell under the cursor right away.
        var step = cellSize + gap
        var col = Math.floor((gridPos.x - dragProxy.width / 2) / step)
        var row = Math.floor((gridPos.y - dragProxy.height / 2) / step)
        col = Math.max(0, Math.min(col, cols - t.cellW))
        row = Math.max(0, Math.min(row, (plasmoidRoot.gridRows || 1) - t.cellH))
        dragProxy.x = col * step
        dragProxy.y = row * step
        tileItem.opacity = 0.35
        updateDragIndicator()
        // Stop the Flickable from stealing the mouse grab while we drag;
        // otherwise the tile's MouseArea gets `canceled` and never sees the move.
        gridScroll.interactive = false
    }

    function moveDrag(gridPos) {
        if (!dragProxy.visible || dragIndex < 0)
            return
        var t = plasmoidRoot.tiles.get(dragIndex)
        var step = cellSize + gap
        var col = Math.floor((gridPos.x - dragProxy.width / 2) / step)
        var row = Math.floor((gridPos.y - dragProxy.height / 2) / step)
        col = Math.max(0, Math.min(col, cols - t.cellW))
        row = Math.max(0, Math.min(row, (plasmoidRoot.gridRows || 1) - t.cellH))
        dragProxy.x = col * step
        dragProxy.y = row * step
        updateDragIndicator()
    }

    function endDrag(gridPos) {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        var step = cellSize + gap
        var col = Math.floor(dragProxy.x / step)
        var row = Math.floor(dragProxy.y / step)
        dragProxy.visible = false
        dropIndicator.visible = false
        var from = dragIndex
        draggingTile = null
        dragIndex = -1
        if (from >= 0)
            plasmoidRoot.placeTile(from, col, row)
    }

    function cancelDrag() {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        dragProxy.visible = false
        dropIndicator.visible = false
        draggingTile = null
        dragIndex = -1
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

    // ── App picker action ────────────────────────────────────────────────
    function pickApp(appId, name, icon) {
        plasmoidRoot.addTile(appId, name, icon || "", "small")
        showPicker = false
    }
}
