/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * GroupLabel — a Windows-Start-Menu-style group header.
 *   - Occupies groupWidth × 1 board cells; the text renders in the upper
 *     part of the reserved row so the grid stays cell-aligned.
 *   - Single click: rename inline.
 *   - Long-press: drag to move the header.
 *   - Hover: a small × button removes the header.
 */

import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Item {
    id: groupRoot

    property int groupIndex: -1
    property var popup: null
    property bool hovered: false
    property bool editing: false
    property bool pressed: false

    opacity: pressed ? 0.65 : 1.0
    Behavior on opacity { NumberAnimation { duration: 90 } }

    // ── Name display ──────────────────────────────────────────────────────
    PlasmaComponents.Label {
        id: nameLabel
        visible: !editing
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            bottom: parent.bottom
            leftMargin: 6
            rightMargin: 6
        }
        text: model.name || ""
        color: Kirigami.Theme.textColor
        opacity: 0.75
        font.weight: Font.DemiBold
        font.pixelSize: Math.round(Kirigami.Theme.defaultFont.pixelSize - 1)
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    // ── Inline rename editor ──────────────────────────────────────────────
    PlasmaComponents.TextField {
        id: editField
        objectName: "groupEditField"
        visible: editing
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            bottom: parent.bottom
            leftMargin: 2
            rightMargin: 2
        }
        font.pixelSize: Math.round(Kirigami.Theme.defaultFont.pixelSize - 1)
        verticalAlignment: TextInput.AlignVCenter
        selectByMouse: true

        function commit() {
            if (!groupRoot.editing)
                return
            groupRoot.editing = false
            var nm = text.trim()
            if (nm !== "" && groupRoot.popup)
                groupRoot.popup.renameGroup(groupRoot.groupIndex, nm)
        }

        onAccepted: commit()
        onActiveFocusChanged: {
            if (!activeFocus)
                commit()
        }
        Keys.onEscapePressed: groupRoot.editing = false
    }

    // ── Input: click = rename, long-press = drag ──────────────────────────
    MouseArea {
        id: mouseArea
        anchors.fill: parent
        enabled: !editing
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        pressAndHoldInterval: 500

        property bool longPressed: false
        property bool dragging: false

        // Independent hold detector (same as Tile.qml): MouseArea.pressAndHold
        // is cancelled by small mouse movements, which would turn a long hold
        // into an accidental rename.
        Timer {
            id: holdTimer
            interval: mouseArea.pressAndHoldInterval
            repeat: false
            onTriggered: {
                mouseArea.longPressed = true
                groupRoot.pressed = false
            }
        }

        onEntered: groupRoot.hovered = true
        onExited: groupRoot.hovered = false

        onPressed: function(mouse) {
            if (mouse.button === Qt.LeftButton) {
                longPressed = false
                dragging = false
                groupRoot.pressed = true
                holdTimer.start()
            }
        }

        onPressAndHold: function(mouse) {
            if (mouse.button === Qt.LeftButton && !dragging) {
                longPressed = true
                dragging = true
                groupRoot.pressed = false
                if (popup)
                    popup.startGroupDrag(groupIndex, groupRoot,
                                         mapToItem(popup.gridArea, mouse.x, mouse.y))
            }
        }

        onPositionChanged: function(mouse) {
            if (dragging && popup)
                popup.moveDrag(mapToItem(popup.gridArea, mouse.x, mouse.y))
        }

        onReleased: function(mouse) {
            if (mouse.button === Qt.LeftButton) {
                groupRoot.pressed = false
                holdTimer.stop()
                if (dragging) {
                    if (popup)
                        popup.endDrag(mapToItem(popup.gridArea, mouse.x, mouse.y))
                } else if (!longPressed) {
                    // Single click → inline rename.
                    editField.text = nameLabel.text
                    groupRoot.editing = true
                    editField.forceActiveFocus()
                    editField.selectAll()
                }
                longPressed = false
                dragging = false
            }
        }

        onCanceled: {
            groupRoot.pressed = false
            holdTimer.stop()
            if (dragging && popup)
                popup.cancelDrag()
            longPressed = false
            dragging = false
        }
    }

    // ── Remove button (hover) ─────────────────────────────────────────────
    // Declared after the MouseArea so it sits on top and receives its own
    // clicks without starting a rename.
    Rectangle {
        id: removeBtn
        objectName: "groupRemoveBtn"
        visible: hovered && !editing && !mouseArea.dragging
        anchors { right: parent.right; top: parent.top; rightMargin: 2 }
        width: 18
        height: 18
        radius: 9
        color: Qt.rgba(0, 0, 0, 0.45)

        Kirigami.Icon {
            anchors.centerIn: parent
            width: 12
            height: 12
            source: "edit-delete-remove"
            color: "white"
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (popup)
                    popup.removeGroup(groupIndex)
            }
        }
    }
}
