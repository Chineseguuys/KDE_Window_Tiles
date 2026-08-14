/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Tile — a single launcher tile.
 *   - Left click:  launch the application (with a press "hit" effect).
 *   - Left long-press: lift and drag to reorder.
 *   - Right click: context menu (resize / remove).
 *
 * The tile is positioned/sized by TilePopup's Repeater via the model's
 * computed cellX/cellY/cellW/cellH roles.
 */

import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Item {
    id: tileRoot

    property int tileIndex: -1
    property var popup: null

    readonly property bool isMedium: model.size === "medium"
    property bool pressed: false
    property bool hovered: false

    // Press feedback: a slight squash.
    scale: pressed ? 0.94 : 1.0
    Behavior on scale { NumberAnimation { duration: 90 } }

    // ── Tile surface ─────────────────────────────────────────────────────
    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 6
        color: tileRoot.pressed
            ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.55)
            : tileRoot.hovered
                ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.16)
                : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.10)
        border.width: 1
        border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.18)
        Behavior on color { ColorAnimation { duration: 90 } }
    }

    // White flash on press — the "hit" effect.
    Rectangle {
        id: flash
        anchors.fill: parent
        radius: bg.radius
        color: "white"
        opacity: 0
    }
    SequentialAnimation {
        id: flashAnim
        NumberAnimation { target: flash; property: "opacity"; from: 0; to: 0.35; duration: 60 }
        NumberAnimation { target: flash; property: "opacity"; from: 0.35; to: 0; duration: 120 }
    }

    // ── Content ──────────────────────────────────────────────────────────
    readonly property int iconDim: Math.round(Math.min(width, height) * (isMedium ? 0.45 : 0.5))
    readonly property int labelHeight: Math.round(Kirigami.Units.gridUnit * (isMedium ? 1.5 : 1.1))
    readonly property int iconTop: Math.round((height - iconDim - labelHeight) / 2)

    Kirigami.Icon {
        id: icon
        width: iconDim
        height: iconDim
        x: (parent.width - iconDim) / 2
        y: iconTop
        source: model.icon || ""
        fallback: "application-x-executable"
    }

    PlasmaComponents.Label {
        id: label
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            leftMargin: 6
            rightMargin: 6
            bottomMargin: 6
        }
        height: labelHeight
        text: model.name || ""
        color: Kirigami.Theme.textColor
        font.pixelSize: isMedium
            ? Math.round(Kirigami.Theme.defaultFont.pixelSize + 2)
            : Math.round(Kirigami.Theme.defaultFont.pixelSize - 1)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        wrapMode: Text.Wrap
        maximumLineCount: isMedium ? 2 : 1
    }

    // ── Input ────────────────────────────────────────────────────────────
    MouseArea {
        id: mouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        pressAndHoldInterval: 500

        property bool longPressed: false
        property bool dragging: false

        // Independent hold detector. MouseArea's pressAndHold signal is
        // silently cancelled when the mouse wanders a few pixels during the
        // hold, which would leave longPressed false and turn the release into
        // an accidental launch. This timer fires regardless of small moves.
        Timer {
            id: holdTimer
            interval: mouseArea.pressAndHoldInterval
            repeat: false
            onTriggered: {
                mouseArea.longPressed = true
                tileRoot.pressed = false   // drop the press highlight
            }
        }

        onEntered: tileRoot.hovered = true
        onExited: tileRoot.hovered = false

        onPressed: function(mouse) {
            if (mouse.button === Qt.LeftButton) {
                longPressed = false
                dragging = false
                tileRoot.pressed = true
                flashAnim.restart()
                holdTimer.start()
            }
        }

        onPressAndHold: function(mouse) {
            if (mouse.button === Qt.LeftButton && !dragging) {
                longPressed = true
                dragging = true
                tileRoot.pressed = false
                if (popup)
                    popup.startDrag(tileIndex, tileRoot,
                                    mapToItem(popup.gridArea, mouse.x, mouse.y))
            }
        }

        onPositionChanged: function(mouse) {
            if (dragging && popup)
                popup.moveDrag(mapToItem(popup.gridArea, mouse.x, mouse.y))
        }

        onReleased: function(mouse) {
            if (mouse.button === Qt.LeftButton) {
                tileRoot.pressed = false
                holdTimer.stop()
                if (dragging) {
                    if (popup)
                        popup.endDrag(mapToItem(popup.gridArea, mouse.x, mouse.y))
                } else if (!longPressed) {
                    if (popup)
                        popup.launchTile(tileIndex)
                }
                // else: held too long without a drag — the press was
                // cancelled by movement, so swallow the click (no launch).
                longPressed = false
                dragging = false
            }
        }

        onCanceled: {
            tileRoot.pressed = false
            holdTimer.stop()
            if (dragging && popup)
                popup.cancelDrag()
            longPressed = false
            dragging = false
        }

        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton && popup)
                popup.openTileMenu(tileIndex)
        }
    }

    // ── Hover action buttons (resize / remove) ───────────────────────────
    // Declared after the MouseArea so they sit on top and receive their own
    // clicks without launching the tile. They are not hover-enabled, so the
    // main MouseArea keeps tracking hover and `hovered` stays true over them.
    Item {
        id: actions
        visible: hovered && !pressed && !mouseArea.dragging
        anchors { top: parent.top; right: parent.right; topMargin: 4; rightMargin: 4 }
        width: removeBtn.width + resizeBtn.width + 4
        height: 20

        Rectangle {
            id: removeBtn
            anchors { left: parent.left; top: parent.top }
            width: 20; height: 20
            radius: 10
            color: Qt.rgba(0, 0, 0, 0.45)
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 13; height: 13
                source: "edit-delete-remove"
                color: "white"
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: { if (popup) popup.removeTile(tileIndex) }
            }
        }

        Rectangle {
            id: resizeBtn
            anchors { left: removeBtn.right; leftMargin: 4; top: parent.top }
            width: 20; height: 20
            radius: 10
            color: Qt.rgba(0, 0, 0, 0.45)
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 13; height: 13
                source: isMedium ? "zoom-out" : "zoom-in"
                color: "white"
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: { if (popup) popup.toggleTileSize(tileIndex) }
            }
        }
    }
}
