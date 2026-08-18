/*
 * SPDX-FileCopyrightText: 2026 Window Tiles contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Window Tiles — a Windows-Start-Menu-style live tile launcher for KDE Plasma 6.
 *
 * Responsibilities of this root file:
 *   - Hold the tile list (the "model") and every mutation (add/remove/move/resize).
 *   - Lay the tiles out into a colUnit × rowUnit grid; small/standard/medium
 *     tiles span 2×2, 4×4 and 8×8 row units respectively.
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
    //   size    – "small" (2×2u) / "standard" (4×4u) / "medium" (8×8u)
    //   cellX/cellY – the tile's own board cell (free placement, persisted)
    ListModel {
        id: tilesModel
    }
    property alias tiles: tilesModel

    // ── Group headers ────────────────────────────────────────────────────
    // Roles: name, cellX (tile-width units), cellY (rowUnit units),
    // cellW (groupWidth), cellH (1 rowUnit tall).
    ListModel {
        id: groupsModel
    }
    property alias groups: groupsModel

    // ── Layout metrics (theme-relative) ──────────────────────────────────
    readonly property int columns: Math.min(20, Math.max(2, Number(Plasmoid.configuration.columns) || 4))
    // Vertical grid unit: one text-label height.
    readonly property int rowUnit: Math.round(Kirigami.Units.gridUnit * 1.6)
    // Horizontal grid unit: half a standard tile width (= 2 row units), so a
    // small tile (2u) fits as one column.
    readonly property int colUnit: rowUnit * 2
    readonly property int gap: Kirigami.Units.smallSpacing

    // `columns`/`tileRows` stay user-facing (standard tiles); the internal
    // coordinate grid is colUnit horizontally and rowUnit vertically.
    readonly property int gridColumns: columns * 2
    readonly property int tileRows: Math.min(20, Math.max(2, Number(Plasmoid.configuration.rows) || 5))
    readonly property int gridRows: tileRows * 4

    // Group headers span three standard tile widths (clamped to the board).
    readonly property int groupWidth: Math.min(3, columns) * 2

    // ── Tile size mapping ────────────────────────────────────────────────
    function normalizeSize(size) {
        if (size === "medium")
            return "medium"
        if (size === "small")
            return "small"
        return "standard"
    }

    // cellW is in colUnit units, cellH is in rowUnit units.
    function sizeMetrics(size) {
        if (size === "medium")
            return { w: 4, h: 8 }
        if (size === "small")
            return { w: 1, h: 2 }
        return { w: 2, h: 4 }
    }

    function nextSize(size) {
        if (size === "small")
            return "standard"
        if (size === "standard")
            return "medium"
        return "small"
    }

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
        Plasmoid.configuration.schemaVersion = 3

        if (typeof Plasmoid.configuration.writeConfig === "function")
            Plasmoid.configuration.writeConfig()
    }

    function loadTiles() {
        tilesModel.clear()
        groupsModel.clear()

        // Coordinate/format migrations:
        //   v<2: cellY was in standard-tile-row units → ×4 to rowUnit.
        //   v<3: cellX was in standard-tile-width units → ×2 to colUnit,
        //        and size "small" meant the standard tile → "standard".
        var v = Number(Plasmoid.configuration.schemaVersion) || 0
        var legacyY = v < 2
        var legacyX = v < 3
        var legacySize = v < 3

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

        function savedX(value) {
            if (typeof value !== "number")
                return -1
            return legacyX ? value * 2 : value
        }
        function savedY(value) {
            if (typeof value !== "number")
                return -1
            return legacyY ? value * 4 : value
        }
        function savedSize(size) {
            if (legacySize && size === "small")
                return "standard"
            return root.normalizeSize(size)
        }

        // Groups first, with their persisted positions (-1 when missing).
        for (var gi = 0; gi < garr.length; ++gi) {
            var g = garr[gi]
            groupsModel.append({
                name: String(g.name || "分组"),
                cellX: savedX(g.x),
                cellY: savedY(g.y),
                cellW: root.groupWidth, cellH: 1
            })
        }
        // Then tiles with persisted positions (-1 when missing, e.g. old data).
        for (var i = 0; i < arr.length; ++i) {
            var t = arr[i]
            var size = savedSize(t.size)
            var m = root.sizeMetrics(size)
            tilesModel.append({
                appId: String(t.id || ""),
                name: String(t.name || ""),
                icon: String(t.icon || ""),
                size: size,
                cellX: savedX(t.x),
                cellY: savedY(t.y),
                cellW: m.w, cellH: m.h
            })
        }

        // Give free cells to entries without a persisted position, then clamp.
        for (var gj = 0; gj < groupsModel.count; ++gj) {
            var ge = groupsModel.get(gj)
            if (ge.cellX < 0 || ge.cellY < 0) {
                var gp = findFreeCell(root.groupWidth, 1, -1, gj)
                groupsModel.setProperty(gj, "cellX", gp ? gp.x : 0)
                groupsModel.setProperty(gj, "cellY", gp ? gp.y : 0)
            }
        }
        for (var j = 0; j < tilesModel.count; ++j) {
            var entry = tilesModel.get(j)
            if (entry.cellX < 0 || entry.cellY < 0) {
                var pos = findFreeCell(entry.cellW, entry.cellH, j, -1)
                tilesModel.setProperty(j, "cellX", pos ? pos.x : 0)
                tilesModel.setProperty(j, "cellY", pos ? pos.y : 0)
            }
        }
        normalizePositions()
        sanitizeGroups()
        if (legacyX || legacyY || legacySize)
            persist()
    }

    // ── Free-placement helpers ───────────────────────────────────────────
    // Refresh derived cellW/cellH from size and clamp positions into the board.
    function normalizePositions() {
        for (var i = 0; i < tilesModel.count; ++i) {
            var m = root.sizeMetrics(tilesModel.get(i).size)
            tilesModel.setProperty(i, "cellW", m.w)
            tilesModel.setProperty(i, "cellH", m.h)
            tilesModel.setProperty(i, "cellX",
                Math.max(0, Math.min(tilesModel.get(i).cellX, root.gridColumns - m.w)))
            tilesModel.setProperty(i, "cellY",
                Math.max(0, Math.min(tilesModel.get(i).cellY, root.gridRows - m.h)))
        }
        for (var g = 0; g < groupsModel.count; ++g) {
            var gr = groupsModel.get(g)
            groupsModel.setProperty(g, "cellW", root.groupWidth)
            groupsModel.setProperty(g, "cellH", 1)
            groupsModel.setProperty(g, "cellX",
                Math.max(0, Math.min(gr.cellX, root.gridColumns - root.groupWidth)))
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
        if (cx < 0 || cy < 0 || cx + w > root.gridColumns || cy + h > root.gridRows)
            return false
        return !tileOverlaps(cx, cy, w, h, ignoreTile)
            && !groupOverlaps(cx, cy, w, h, ignoreGroup)
    }

    // First top-left free position for a w×h footprint, or null when full.
    // `w` is in colUnit units, `h` is in rowUnit units.
    function findFreeCell(w, h, ignoreTile, ignoreGroup) {
        if (ignoreTile === undefined)
            ignoreTile = -1
        if (ignoreGroup === undefined)
            ignoreGroup = -1
        for (var r = 0; r < root.gridRows; ++r) {
            for (var c = 0; c + w <= root.gridColumns; ++c) {
                if (isCellFree(c, r, w, h, ignoreTile, ignoreGroup))
                    return { x: c, y: r }
            }
        }
        return null
    }

    // ── Mutations ────────────────────────────────────────────────────────
    function addTile(appId, name, icon, size) {
        var normalized = root.normalizeSize(size)
        var m = root.sizeMetrics(normalized)
        var pos = findFreeCell(m.w, m.h, -1, -1)
        if (!pos)
            return false   // board is full: reject instead of overlapping
        tilesModel.append({
            appId: appId, name: name, icon: icon || "",
            size: normalized,
            cellX: pos.x,
            cellY: pos.y,
            cellW: m.w, cellH: m.h
        })
        persist()
        return true
    }

    function removeTile(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        tilesModel.remove(index)
        persist()
    }

    // Resize a tile to an explicit size (used by the right-click menu).
    function setTileSize(index, size) {
        if (index < 0 || index >= tilesModel.count)
            return
        var newSize = root.normalizeSize(size)
        var t = tilesModel.get(index)
        if (t.size === newSize)
            return
        var m = root.sizeMetrics(newSize)
        var cx = Math.min(t.cellX, root.gridColumns - m.w)
        var cy = Math.min(t.cellY, root.gridRows - m.h)
        if (!isCellFree(cx, cy, m.w, m.h, index, -1)) {
            // No room at the current spot — fall back to any free cell.
            var pos = findFreeCell(m.w, m.h, index, -1)
            if (!pos)
                return   // board is full for this size: keep as-is
            cx = pos.x
            cy = pos.y
        }
        tilesModel.setProperty(index, "size", newSize)
        tilesModel.setProperty(index, "cellW", m.w)
        tilesModel.setProperty(index, "cellH", m.h)
        tilesModel.setProperty(index, "cellX", cx)
        tilesModel.setProperty(index, "cellY", cy)
        persist()
    }

    // Cycle to the next size (used by the hover action button).
    function toggleTileSize(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        root.setTileSize(index, root.nextSize(tilesModel.get(index).size))
    }

    // Drop a tile at the given board cell. The move is rejected (the tile
    // keeps its old spot) when the target is occupied or out of bounds.
    function placeTile(index, cellX, cellY) {
        if (index < 0 || index >= tilesModel.count)
            return
        var t = tilesModel.get(index)
        var w = t.cellW, h = t.cellH
        cellX = Math.max(0, Math.min(cellX, root.gridColumns - w))
        cellY = Math.max(0, Math.min(cellY, root.gridRows - h))
        if (!isCellFree(cellX, cellY, w, h, index, -1))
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
        var pos = findFreeCell(root.groupWidth, 1, -1, -1)
        if (!pos)
            return false   // no free 3-wide slot
        groupsModel.append({
            name: "分组 " + (groupsModel.count + 1),
            cellX: pos.x,
            cellY: pos.y,
            cellW: root.groupWidth, cellH: 1
        })
        persist()
        return true
    }

    // Keep headers and tiles from overlapping after loading legacy data or
    // clamping on board resize: conflicting headers are moved to a free slot,
    // or dropped when the board has no room.
    function sanitizeGroups() {
        for (var i = 0; i < groupsModel.count; ++i) {
            var g = groupsModel.get(i)
            if (isCellFree(g.cellX, g.cellY, g.cellW, g.cellH, -1, i))
                continue
            var pos = findFreeCell(root.groupWidth, 1, -1, i)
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
        cellX = Math.max(0, Math.min(cellX, root.gridColumns - w))
        cellY = Math.max(0, Math.min(cellY, root.gridRows - h))
        if (!isCellFree(cellX, cellY, w, h, -1, index))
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
