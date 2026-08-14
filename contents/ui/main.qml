/*
 * SPDX-FileCopyrightText: 2026 Window Tiles contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Window Tiles — a Windows-Start-Menu-style live tile launcher for KDE Plasma 6.
 *
 * Responsibilities of this root file:
 *   - Hold the tile list (the "model") and every mutation (add/remove/move/resize).
 *   - Lay the tiles out into `columns` columns; a "medium" tile spans 2×2 cells.
 *   - Enumerate the installed applications via the Kicker AppsModel and keep a
 *     `favoriteId → row` index so a persisted tile can be launched again later.
 *   - Persist the tile list as a JSON string in the applet configuration.
 *   - Declare compactRepresentation (panel button) and fullRepresentation (popup).
 */

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.kicker 0.1 as Kicker

PlasmoidItem {
    id: root

    // ── Tile data model ─────────────────────────────────────────────────
    // Roles:
    //   appId   – KService storage id (e.g. "org.kde.dolphin.desktop")
    //   name    – display name
    //   icon    – icon name (resolved at render time, so themes stay in sync)
    //   size    – "small" (1×1) or "medium" (2×2)
    //   cellX/cellY – the tile's own board cell (free placement, persisted)
    ListModel {
        id: tilesModel
    }
    property alias tiles: tilesModel

    // ── Layout metrics (theme-relative) ──────────────────────────────────
    readonly property int columns: Math.min(20, Math.max(2, Number(Plasmoid.configuration.columns) || 4))
    readonly property int cellSize: Math.round(Kirigami.Units.gridUnit * 5)
    readonly property int gap: Kirigami.Units.smallSpacing

    // The tile board is a columns × gridRows grid (both configurable in the
    // applet settings, up to 20×20). Every tile keeps its own cell position
    // (free placement) — there is no automatic packing, so dragged tiles stay
    // exactly where they are dropped.
    readonly property int gridRows: Math.min(20, Math.max(2, Number(Plasmoid.configuration.rows) || 5))

    // ── Application catalogue ────────────────────────────────────────────
    // A raw Kicker.AppsModel with an empty entryPath enumerates the top-level
    // *categories*, not the apps themselves (each category is a sub-model).
    // The flat list of every installed app lives in RootModel's special
    // "All Applications" sub-model, obtained via modelForRow(0) after refresh.
    Kicker.RootModel {
        id: rootModel
        flat: true
        sorted: true
        showSeparators: false
        autoPopulate: true
        paginate: false
        appletInterface: Plasmoid

        showAllApps: true
        showAllAppsCategorized: false
        showRecentApps: false
        showRecentDocs: false
        showRecentFolders: false
        showFavoritesPlaceholder: false
        showPowerSession: false
        showRootSeparator: false
    }

    // The flat, sorted list of all apps (the "All Applications" sub-model).
    property var allAppsModel: null

    // favoriteId → row (within allAppsModel)  and  favoriteId → { name, icon }
    property var appRows: ({})
    property var appMeta: ({})

    // Resolve the "All Applications" sub-model once RootModel has populated.
    // RootModel emits `refreshed` on every (re)build, including app installs.
    function resolveAllApps() {
        // Drop stale row indices: the model is rebuilt from scratch on refresh.
        appRows = {}
        appMeta = {}

        var m = null
        for (var i = 0; i < rootModel.count; ++i) {
            var candidate = rootModel.modelForRow(i)
            if (candidate && candidate.description === "KICKER_ALL_MODEL") {
                m = candidate
                break
            }
        }
        // Fallback: with every other top-level entry disabled, "All Applications"
        // is always the first row.
        if (!m && rootModel.count > 0)
            m = rootModel.modelForRow(0)

        allAppsModel = m
        console.log("WindowTiles: resolveAllApps ->",
                    m ? ("count=" + m.count) : "NULL",
                    "rootModel.rows=" + rootModel.count)
    }

    Connections {
        target: rootModel
        function onRefreshed() { root.resolveAllApps() }
    }

    // Scan the flat apps model into a lookup map. The Repeater re-instantiates
    // when allAppsModel changes, rebuilding appRows/appMeta.
    Repeater {
        id: appScanner
        model: root.allAppsModel
        delegate: Item {
            Component.onCompleted: {
                var fid = model.favoriteId
                if (fid !== undefined && fid !== null && fid !== "") {
                    root.appRows[fid] = index
                    root.appMeta[fid] = {
                        name: String(model.display || ""),
                        icon: String(model.decoration || "")
                    }
                }
            }
        }
    }

    // ── Persistence ──────────────────────────────────────────────────────
    function persist() {
        var arr = []
        for (var i = 0; i < tilesModel.count; ++i) {
            var t = tilesModel.get(i)
            arr.push({ id: t.appId, name: t.name, icon: t.icon, size: t.size,
                       x: t.cellX, y: t.cellY })
        }
        Plasmoid.configuration.tilesJson = JSON.stringify(arr)
        if (typeof Plasmoid.configuration.writeConfig === "function")
            Plasmoid.configuration.writeConfig()
    }

    function loadTiles() {
        tilesModel.clear()
        var arr = []
        try {
            var parsed = JSON.parse(Plasmoid.configuration.tilesJson || "[]")
            if (Array.isArray(parsed))
                arr = parsed
        } catch (e) {
            arr = []
        }

        // Pass 1: append with persisted positions (-1 when missing, e.g. old data).
        for (var i = 0; i < arr.length; ++i) {
            var t = arr[i]
            var size = t.size === "medium" ? "medium" : "small"
            var w = size === "medium" ? 2 : 1
            tilesModel.append({
                appId: String(t.id || ""),
                name: String(t.name || ""),
                icon: String(t.icon || ""),
                size: size,
                cellX: typeof t.x === "number" ? t.x : -1,
                cellY: typeof t.y === "number" ? t.y : -1,
                cellW: w, cellH: w
            })
        }

        // Pass 2: give free cells to tiles without a persisted position,
        // then clamp everything into the board.
        for (var j = 0; j < tilesModel.count; ++j) {
            var entry = tilesModel.get(j)
            if (entry.cellX < 0 || entry.cellY < 0) {
                var pos = findFreeCell(entry.cellW, entry.cellH, j)
                tilesModel.setProperty(j, "cellX", pos ? pos.x : 0)
                tilesModel.setProperty(j, "cellY", pos ? pos.y : 0)
            }
        }
        normalizePositions()
    }

    // ── Free-placement helpers ───────────────────────────────────────────
    // Refresh derived cellW/cellH from size and clamp positions into the board.
    function normalizePositions() {
        for (var i = 0; i < tilesModel.count; ++i) {
            var medium = tilesModel.get(i).size === "medium"
            var w = medium ? 2 : 1
            tilesModel.setProperty(i, "cellW", w)
            tilesModel.setProperty(i, "cellH", w)
            tilesModel.setProperty(i, "cellX",
                Math.max(0, Math.min(tilesModel.get(i).cellX, root.columns - w)))
            tilesModel.setProperty(i, "cellY",
                Math.max(0, Math.min(tilesModel.get(i).cellY, root.gridRows - w)))
        }
    }

    // Axis-aligned rectangle overlap test; ignoreIndex is skipped (the tile
    // being dragged or resized must not block itself).
    function overlapsCell(cx, cy, w, h, ignoreIndex) {
        for (var i = 0; i < tilesModel.count; ++i) {
            if (i === ignoreIndex)
                continue
            var t = tilesModel.get(i)
            if (cx < t.cellX + t.cellW && cx + w > t.cellX
                    && cy < t.cellY + t.cellH && cy + h > t.cellY)
                return true
        }
        return false
    }

    function isCellFree(cx, cy, w, h, ignoreIndex) {
        if (cx < 0 || cy < 0 || cx + w > root.columns || cy + h > root.gridRows)
            return false
        return !overlapsCell(cx, cy, w, h, ignoreIndex)
    }

    // First top-left free position for a w×h footprint, or null when full.
    function findFreeCell(w, h, ignoreIndex) {
        for (var r = 0; r < root.gridRows; ++r) {
            for (var c = 0; c + w <= root.columns; ++c) {
                if (isCellFree(c, r, w, h, ignoreIndex))
                    return { x: c, y: r }
            }
        }
        return null
    }

    // ── Mutations ────────────────────────────────────────────────────────
    function addTile(appId, name, icon, size) {
        var w = size === "medium" ? 2 : 1
        var pos = findFreeCell(w, w, -1)
        tilesModel.append({
            appId: appId, name: name, icon: icon || "",
            size: size === "medium" ? "medium" : "small",
            cellX: pos ? pos.x : 0,
            cellY: pos ? pos.y : 0,
            cellW: w, cellH: w
        })
        persist()
    }

    function removeTile(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        tilesModel.remove(index)
        persist()
    }

    function toggleTileSize(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        var t = tilesModel.get(index)
        var newSize = t.size === "medium" ? "small" : "medium"
        var w = newSize === "medium" ? 2 : 1
        var cx = Math.min(t.cellX, root.columns - w)
        var cy = Math.min(t.cellY, root.gridRows - w)
        if (!isCellFree(cx, cy, w, w, index)) {
            // No room at the current spot — fall back to any free cell.
            var pos = findFreeCell(w, w, index)
            if (!pos)
                return   // board is full for this size: keep as-is
            cx = pos.x
            cy = pos.y
        }
        tilesModel.setProperty(index, "size", newSize)
        tilesModel.setProperty(index, "cellW", w)
        tilesModel.setProperty(index, "cellH", w)
        tilesModel.setProperty(index, "cellX", cx)
        tilesModel.setProperty(index, "cellY", cy)
        persist()
    }

    // Drop a tile at the given board cell. The move is rejected (the tile
    // keeps its old spot) when the target is occupied or out of bounds.
    function placeTile(index, cellX, cellY) {
        if (index < 0 || index >= tilesModel.count)
            return
        var t = tilesModel.get(index)
        var w = t.cellW, h = t.cellH
        cellX = Math.max(0, Math.min(cellX, root.columns - w))
        cellY = Math.max(0, Math.min(cellY, root.gridRows - h))
        if (!isCellFree(cellX, cellY, w, h, index))
            return
        tilesModel.setProperty(index, "cellX", cellX)
        tilesModel.setProperty(index, "cellY", cellY)
        persist()
    }

    function clearTiles() {
        tilesModel.clear()
        persist()
    }

    // ── Launch ───────────────────────────────────────────────────────────
    function launchTile(index) {
        if (index < 0 || index >= tilesModel.count)
            return

        var t = tilesModel.get(index)
        var row = root.appRows[t.appId]

        console.log("WindowTiles: launch", JSON.stringify(t.name),
                    "appId=", JSON.stringify(t.appId),
                    "cachedRow=", row,
                    "catalogCount=", root.allAppsModel ? root.allAppsModel.count : -1,
                    "indexedApps=", Object.keys(root.appRows).length)

        // Fast path: the Repeater-built favouriteId → row index.
        if (row === undefined || row < 0)
            row = root.findRowByAppId(t.appId)

        if (root.allAppsModel && row !== undefined && row >= 0) {
            var ok = root.allAppsModel.trigger(row, "", null)
            console.log("WindowTiles: trigger(row=" + row + ") =>", ok)
        } else {
            // The app was probably uninstalled after the tile was added.
            console.warn("WindowTiles: application not found in catalogue:", JSON.stringify(t.appId))
        }

        // A tile click always dismisses the launcher, launch succeeded or not.
        root.expanded = false
    }

    // Fallback lookup: scan the flat all-apps model for a matching storage id.
    // Kicker exposes favouriteId at role 259 (Qt::UserRole + 3); verified against
    // Plasma 6.7's kicker plugin. Only used if the Repeater-built index is stale.
    function findRowByAppId(appId) {
        if (!root.allAppsModel || !appId)
            return -1
        for (var i = 0; i < root.allAppsModel.count; ++i) {
            var fid = root.allAppsModel.data(root.allAppsModel.index(i, 0), 259)
            if (fid === appId)
                return i
        }
        return -1
    }

    // ── Init ─────────────────────────────────────────────────────────────
    Component.onCompleted: {
        loadTiles()
        resolveAllApps()
    }

    // Re-clamp tile positions when the board size is changed in the settings.
    Connections {
        target: Plasmoid.configuration
        function onColumnsChanged() { root.normalizePositions() }
        function onRowsChanged() { root.normalizePositions() }
    }

    hideOnWindowDeactivate: true

    // ── Panel (compact) representation ───────────────────────────────────
    compactRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
        Layout.fillHeight: true

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.medium
            height: width
            source: "start-here-kde"
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    // ── Popup (full) representation ──────────────────────────────────────
    fullRepresentation: TilePopup {
        plasmoidRoot: root
    }
}
