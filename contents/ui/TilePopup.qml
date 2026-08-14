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

    // Exposed so Tile.qml can map drag coordinates into the grid space.
    property alias gridArea: gridArea

    readonly property int pad: Kirigami.Units.mediumSpacing
    readonly property int headerHeight: Math.round(Kirigami.Units.gridUnit * 2)
    readonly property int cellSize: plasmoidRoot ? plasmoidRoot.cellSize : 88
    readonly property int gap: plasmoidRoot ? plasmoidRoot.gap : 6
    readonly property int cols: plasmoidRoot ? plasmoidRoot.columns : 3

    readonly property int gridWidth: cols * cellSize + (cols - 1) * gap
    readonly property int gridHeight: Math.max(1, (plasmoidRoot ? plasmoidRoot.gridRows : 0)) * (cellSize + gap) - gap
    readonly property int maxGridHeight: cellSize * 4 + gap * 3
    readonly property int viewGridHeight: Math.min(gridHeight, maxGridHeight)

    readonly property int contentW: gridWidth + 2 * pad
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
    function startDrag(index, tileItem) {
        dragIndex = index
        draggingTile = tileItem
        var t = plasmoidRoot.tiles.get(index)
        dragProxy.width = tileItem.width
        dragProxy.height = tileItem.height
        dragProxyIcon.source = t.icon
        dragProxy.visible = true
        var gp = tileItem.mapToItem(gridArea, tileItem.width / 2, tileItem.height / 2)
        dragProxy.x = gp.x - dragProxy.width / 2
        dragProxy.y = gp.y - dragProxy.height / 2
        tileItem.opacity = 0.35
        // Stop the Flickable from stealing the mouse grab while we drag;
        // otherwise the tile's MouseArea gets `canceled` and never sees the move.
        gridScroll.interactive = false
    }

    function moveDrag(gridPos) {
        if (!dragProxy.visible)
            return
        dragProxy.x = gridPos.x - dragProxy.width / 2
        dragProxy.y = gridPos.y - dragProxy.height / 2
    }

    function endDrag(gridPos) {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        var target = indexAtGridPos(gridPos.x, gridPos.y)
        dragProxy.visible = false
        var from = dragIndex
        draggingTile = null
        dragIndex = -1
        if (target >= 0 && target !== from)
            plasmoidRoot.moveTile(from, target)
    }

    function cancelDrag() {
        gridScroll.interactive = true
        if (draggingTile)
            draggingTile.opacity = 1.0
        dragProxy.visible = false
        draggingTile = null
        dragIndex = -1
    }

    // Map a point in gridArea coordinates to the tile index under it (-1 if empty).
    function indexAtGridPos(x, y) {
        var col = Math.floor(x / (cellSize + gap))
        var row = Math.floor(y / (cellSize + gap))
        for (var i = 0; i < plasmoidRoot.tiles.count; ++i) {
            var t = plasmoidRoot.tiles.get(i)
            if (col >= t.cellX && col < t.cellX + t.cellW
                    && row >= t.cellY && row < t.cellY + t.cellH)
                return i
        }
        return -1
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
