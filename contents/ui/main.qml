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
    //   cellX/cellY/cellW/cellH – computed by relayout()
    ListModel {
        id: tilesModel
    }
    property alias tiles: tilesModel

    // ── Layout metrics (theme-relative) ──────────────────────────────────
    readonly property int columns: Math.max(2, Number(Plasmoid.configuration.columns) || 3)
    readonly property int cellSize: Math.round(Kirigami.Units.gridUnit * 5)
    readonly property int gap: Kirigami.Units.smallSpacing

    // Updated by relayout(); read by the popup to size itself.
    property int gridRows: 0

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
            arr.push({ id: t.appId, name: t.name, icon: t.icon, size: t.size })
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
        for (var i = 0; i < arr.length; ++i) {
            var t = arr[i]
            tilesModel.append({
                appId: String(t.id || ""),
                name: String(t.name || ""),
                icon: String(t.icon || ""),
                size: t.size === "medium" ? "medium" : "small",
                cellX: 0, cellY: 0, cellW: 1, cellH: 1
            })
        }
        relayout()
    }

    // ── Packing layout ───────────────────────────────────────────────────
    // Flow-pack tiles left-to-right, top-to-bottom into `columns` columns,
    // using a sparse occupancy grid so 2×2 "medium" tiles skip occupied cells.
    function relayout() {
        var cols = root.columns
        var occ = {}
        var rows = 0
        for (var i = 0; i < tilesModel.count; ++i) {
            var medium = tilesModel.get(i).size === "medium"
            var w = medium ? 2 : 1
            var h = medium ? 2 : 1
            if (w > cols)
                w = cols

            var placed = false, r = 0, c = 0
            for (r = 0; !placed; ++r) {
                for (c = 0; c + w <= cols; ++c) {
                    var fits = true
                    for (var rr = r; rr < r + h && fits; ++rr)
                        for (var cc = c; cc < c + w && fits; ++cc)
                            if (occ[rr + ":" + cc]) { fits = false; break }
                    if (fits) { placed = true; break }
                }
                if (placed)
                    break
            }

            for (var rr2 = r; rr2 < r + h; ++rr2)
                for (var cc2 = c; cc2 < c + w; ++cc2)
                    occ[rr2 + ":" + cc2] = true

            tilesModel.setProperty(i, "cellX", c)
            tilesModel.setProperty(i, "cellY", r)
            tilesModel.setProperty(i, "cellW", w)
            tilesModel.setProperty(i, "cellH", h)
            rows = Math.max(rows, r + h)
        }
        root.gridRows = rows
    }

    // ── Mutations ────────────────────────────────────────────────────────
    function addTile(appId, name, icon, size) {
        tilesModel.append({
            appId: appId, name: name, icon: icon || "",
            size: size === "medium" ? "medium" : "small",
            cellX: 0, cellY: 0, cellW: 1, cellH: 1
        })
        relayout()
        persist()
    }

    function removeTile(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        tilesModel.remove(index)
        relayout()
        persist()
    }

    function toggleTileSize(index) {
        if (index < 0 || index >= tilesModel.count)
            return
        var cur = tilesModel.get(index).size
        tilesModel.setProperty(index, "size", cur === "medium" ? "small" : "medium")
        relayout()
        persist()
    }

    function moveTile(from, to) {
        if (from === to || from < 0 || from >= tilesModel.count)
            return
        var arr = []
        for (var i = 0; i < tilesModel.count; ++i) {
            var t = tilesModel.get(i)
            arr.push({ appId: t.appId, name: t.name, icon: t.icon, size: t.size })
        }
        var item = arr.splice(from, 1)[0]
        var dest = to
        if (from < to)
            dest = to - 1
        dest = Math.max(0, Math.min(arr.length, dest))
        arr.splice(dest, 0, item)
        rebuildFromArray(arr)
        persist()
    }

    function rebuildFromArray(arr) {
        tilesModel.clear()
        for (var i = 0; i < arr.length; ++i) {
            tilesModel.append({
                appId: arr[i].appId, name: arr[i].name, icon: arr[i].icon,
                size: arr[i].size, cellX: 0, cellY: 0, cellW: 1, cellH: 1
            })
        }
        relayout()
    }

    function clearTiles() {
        tilesModel.clear()
        relayout()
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
