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

    // ── Group headers ────────────────────────────────────────────────────
    // Roles: name, cellX, cellY, cellW (groupWidth), cellH (1).
    // A header reserves one full board row so the cell-snap layout stays
    // intact; the text itself renders in the upper part of that row.
    ListModel {
        id: groupsModel
    }
    property alias groups: groupsModel

    // ── Layout metrics (theme-relative) ──────────────────────────────────
    readonly property int columns: Math.min(20, Math.max(2, Number(Plasmoid.configuration.columns) || 4))
    readonly property int cellSize: Math.round(Kirigami.Units.gridUnit * 5)
    readonly property int gap: Kirigami.Units.smallSpacing

    // The tile board is a columns × gridRows grid (both configurable in the
    // applet settings, up to 20×20). Every tile keeps its own cell position
    // (free placement) — there is no automatic packing, so dragged tiles stay
    // exactly where they are dropped.
    readonly property int gridRows: Math.min(20, Math.max(2, Number(Plasmoid.configuration.rows) || 5))

    // Group headers span three standard tile widths (clamped to the board).
    readonly property int groupWidth: Math.min(3, columns)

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

        var garr = []
        for (var j = 0; j < groupsModel.count; ++j) {
            var g = groupsModel.get(j)
            garr.push({ name: g.name, x: g.cellX, y: g.cellY })
        }
        Plasmoid.configuration.groupsJson = JSON.stringify(garr)

        if (typeof Plasmoid.configuration.writeConfig === "function")
            Plasmoid.configuration.writeConfig()
    }

    function loadTiles() {
        tilesModel.clear()
        groupsModel.clear()

        var arr = [], garr = []
        try {
            var parsed = JSON.parse(Plasmoid.configuration.tilesJson || "[]")
            if (Array.isArray(parsed))
                arr = parsed
        } catch (e) { arr = [] }
        try {
            var parsedG = JSON.parse(Plasmoid.configuration.groupsJson || "[]")
            if (Array.isArray(parsedG))
                garr = parsedG
        } catch (e) { garr = [] }

        // Groups first, with their persisted positions (-1 when missing).
        for (var gi = 0; gi < garr.length; ++gi) {
            var g = garr[gi]
            groupsModel.append({
                name: String(g.name || "分组"),
                cellX: typeof g.x === "number" ? g.x : -1,
                cellY: typeof g.y === "number" ? g.y : -1,
                cellW: root.groupWidth, cellH: 1
            })
        }
        // Then tiles with persisted positions (-1 when missing, e.g. old data).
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

        // Give free cells to entries without a persisted position, then clamp.
        for (var gj = 0; gj < groupsModel.count; ++gj) {
            var ge = groupsModel.get(gj)
            if (ge.cellX < 0 || ge.cellY < 0) {
                var gp = findFreeGroupCell(gj)
                groupsModel.setProperty(gj, "cellX", gp ? gp.x : 0)
                groupsModel.setProperty(gj, "cellY", gp ? gp.y : 0)
            }
        }
        for (var j = 0; j < tilesModel.count; ++j) {
            var entry = tilesModel.get(j)
            if (entry.cellX < 0 || entry.cellY < 0) {
                var pos = findFreeTileCell(entry.cellW, entry.cellH, j)
                tilesModel.setProperty(j, "cellX", pos ? pos.x : 0)
                tilesModel.setProperty(j, "cellY", pos ? pos.y : 0)
            }
        }
        normalizePositions()
        sanitizeGroups()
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
        for (var g = 0; g < groupsModel.count; ++g) {
            var gr = groupsModel.get(g)
            groupsModel.setProperty(g, "cellW", root.groupWidth)
            groupsModel.setProperty(g, "cellH", 1)
            groupsModel.setProperty(g, "cellX",
                Math.max(0, Math.min(gr.cellX, root.columns - root.groupWidth)))
            groupsModel.setProperty(g, "cellY",
                Math.max(0, Math.min(gr.cellY, root.gridRows - 1)))
        }
    }

    // Axis-aligned rectangle overlap tests; the ignore indices are the
    // entries being dragged/resized, which must not block themselves.
    function tileOverlaps(cx, cy, w, h, ignoreTile) {
        for (var i = 0; i < tilesModel.count; ++i) {
            if (i === ignoreTile)
                continue
            var t = tilesModel.get(i)
            if (cx < t.cellX + t.cellW && cx + w > t.cellX
                    && cy < t.cellY + t.cellH && cy + h > t.cellY)
                return true
        }
        return false
    }

    function groupOverlaps(cx, cy, w, h, ignoreGroup) {
        for (var i = 0; i < groupsModel.count; ++i) {
            if (i === ignoreGroup)
                continue
            var g = groupsModel.get(i)
            if (cx < g.cellX + g.cellW && cx + w > g.cellX
                    && cy < g.cellY + g.cellH && cy + h > g.cellY)
                return true
        }
        return false
    }

    function isCellFree(cx, cy, w, h, ignoreTile, ignoreGroup) {
        if (ignoreTile === undefined)
            ignoreTile = -1
        if (ignoreGroup === undefined)
            ignoreGroup = -1
        if (cx < 0 || cy < 0 || cx + w > root.columns || cy + h > root.gridRows)
            return false
        return !tileOverlaps(cx, cy, w, h, ignoreTile)
            && !groupOverlaps(cx, cy, w, h, ignoreGroup)
    }

    // A group header row is rendered as a thin strip. Therefore the layout
    // invariant is stronger than simple rectangle overlap: a header and any
    // tile must never share a row (including a medium tile that spans into
    // the header row), otherwise the full-height tile is drawn in a compressed
    // row and overlaps the tiles below.
    function tileUsesRow(row, ignoreTile) {
        for (var i = 0; i < tilesModel.count; ++i) {
            if (i === ignoreTile)
                continue
            var t = tilesModel.get(i)
            if (t.cellX < 0 || t.cellY < 0)
                continue
            if (t.cellY <= row && row < t.cellY + t.cellH)
                return true
        }
        return false
    }

    function groupUsesRow(row, ignoreGroup) {
        for (var i = 0; i < groupsModel.count; ++i) {
            if (i === ignoreGroup)
                continue
            var g = groupsModel.get(i)
            if (g.cellX < 0 || g.cellY < 0)
                continue
            if (g.cellY === row)
                return true
        }
        return false
    }

    // Placement check for tiles: no group may exist on any row touched by
    // the tile, because every group row is rendered at headerRowHeight.
    function isCellFreeForTile(cx, cy, w, h, ignoreTile) {
        if (ignoreTile === undefined)
            ignoreTile = -1
        if (!isCellFree(cx, cy, w, h, ignoreTile, -1))
            return false
        for (var r = cy; r < cy + h; ++r) {
            if (groupUsesRow(r, -1))
                return false
        }
        return true
    }

    // Placement check for group headers: the whole target row must be free
    // of tiles (the header itself may share a row only with other headers).
    function isCellFreeForGroup(cx, cy, w, h, ignoreGroup) {
        if (ignoreGroup === undefined)
            ignoreGroup = -1
        if (!isCellFree(cx, cy, w, h, -1, ignoreGroup))
            return false
        for (var r = cy; r < cy + h; ++r) {
            if (tileUsesRow(r, -1))
                return false
        }
        return true
    }

    // First top-left free position for a tile footprint, or null when full.
    function findFreeTileCell(w, h, ignoreTile) {
        if (ignoreTile === undefined)
            ignoreTile = -1
        for (var r = 0; r < root.gridRows; ++r) {
            for (var c = 0; c + w <= root.columns; ++c) {
                if (isCellFreeForTile(c, r, w, h, ignoreTile))
                    return { x: c, y: r }
            }
        }
        return null
    }

    // First row with no tile in it that also has a free groupWidth slot.
    function findFreeGroupCell(ignoreGroup) {
        if (ignoreGroup === undefined)
            ignoreGroup = -1
        for (var r = 0; r < root.gridRows; ++r) {
            if (tileUsesRow(r, -1))
                continue
            for (var c = 0; c + root.groupWidth <= root.columns; ++c) {
                if (isCellFreeForGroup(c, r, root.groupWidth, 1, ignoreGroup))
                    return { x: c, y: r }
            }
        }
        return null
    }

    // Raw footprint-only search. Tile and group placements must use the
    // row-aware findFreeTileCell()/findFreeGroupCell() helpers above.
    function findFreeCell(w, h, ignoreTile, ignoreGroup) {
        if (ignoreTile === undefined)
            ignoreTile = -1
        if (ignoreGroup === undefined)
            ignoreGroup = -1
        for (var r = 0; r < root.gridRows; ++r) {
            for (var c = 0; c + w <= root.columns; ++c) {
                if (isCellFree(c, r, w, h, ignoreTile, ignoreGroup))
                    return { x: c, y: r }
            }
        }
        return null
    }

    // ── Mutations ────────────────────────────────────────────────────────
    function addTile(appId, name, icon, size) {
        var w = size === "medium" ? 2 : 1
        var pos = findFreeTileCell(w, w, -1)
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
        if (!isCellFreeForTile(cx, cy, w, w, index)) {
            // No room at the current spot — fall back to any free cell.
            var pos = findFreeTileCell(w, w, index)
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
        if (!isCellFreeForTile(cellX, cellY, w, h, index))
            return
        tilesModel.setProperty(index, "cellX", cellX)
        tilesModel.setProperty(index, "cellY", cellY)
        persist()
    }

    function clearTiles() {
        tilesModel.clear()
        persist()
    }

    // ── Group mutations ──────────────────────────────────────────────────
    function addGroup() {
        var pos = findFreeGroupCell(-1)
        if (!pos)
            return false   // no tile-free row with a free 3-wide slot
        groupsModel.append({
            name: "分组 " + (groupsModel.count + 1),
            cellX: pos.x,
            cellY: pos.y,
            cellW: root.groupWidth, cellH: 1
        })
        persist()
        return true
    }

    // Keep the "headers never share a row with tiles" invariant. A header row
    // is rendered as a thin strip, so a header landing on an occupied row
    // would visually crush the tiles around it. Used after loading legacy
    // data or clamping on board resize: conflicting headers are moved to a
    // free row, or dropped when the board has no room.
    function sanitizeGroups() {
        for (var i = 0; i < groupsModel.count; ++i) {
            var g = groupsModel.get(i)
            if (isCellFreeForGroup(g.cellX, g.cellY, g.cellW, g.cellH, i))
                continue
            var pos = findFreeGroupCell(i)
            if (pos) {
                groupsModel.setProperty(i, "cellX", pos.x)
                groupsModel.setProperty(i, "cellY", pos.y)
            } else {
                groupsModel.remove(i)
                --i
            }
        }
    }

    function renameGroup(index, name) {
        if (index < 0 || index >= groupsModel.count)
            return
        groupsModel.setProperty(index, "name", name)
        persist()
    }

    function removeGroup(index) {
        if (index < 0 || index >= groupsModel.count)
            return
        groupsModel.remove(index)
        persist()
    }

    // Drop a group header at the given board cell (rejected when occupied).
    function placeGroup(index, cellX, cellY) {
        if (index < 0 || index >= groupsModel.count)
            return
        var g = groupsModel.get(index)
        var w = g.cellW, h = g.cellH
        cellX = Math.max(0, Math.min(cellX, root.columns - w))
        cellY = Math.max(0, Math.min(cellY, root.gridRows - h))
        if (!isCellFreeForGroup(cellX, cellY, w, h, index))
            return
        groupsModel.setProperty(index, "cellX", cellX)
        groupsModel.setProperty(index, "cellY", cellY)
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
        function onColumnsChanged() {
            root.normalizePositions()
            root.sanitizeGroups()
            root.persist()
        }
        function onRowsChanged() {
            root.normalizePositions()
            root.sanitizeGroups()
            root.persist()
        }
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
