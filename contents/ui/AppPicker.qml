/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * AppPicker — a full-cover overlay with a search field and the list of
 * installed applications. Clicking an entry adds it as a tile.
 *
 * The list is the shared Kicker.AppsModel from the applet root, so the
 * "add" flow uses exactly the same catalogue the launcher uses at runtime.
 */

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Rectangle {
    id: picker

    property var popup: null

    // Exposed so TilePopup can clear the query when opening the picker.
    property alias searchField: searchField

    color: Kirigami.Theme.backgroundColor
    radius: 6
    clip: true

    readonly property var appModel: popup && popup.plasmoidRoot ? popup.plasmoidRoot.allAppsModel : null

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.mediumSpacing
        spacing: Kirigami.Units.mediumSpacing

        RowLayout {
            Layout.fillWidth: true

            PlasmaComponents.Label {
                text: "添加磁贴"
                font.weight: Font.Bold
            }

            Item { Layout.fillWidth: true }

            PlasmaComponents.Button {
                text: "关闭"
                icon.name: "dialog-close"
                onClicked: {
                    if (popup)
                        popup.showPicker = false
                }
            }
        }

        PlasmaComponents.TextField {
            id: searchField
            Layout.fillWidth: true
            placeholderText: "搜索应用…"
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            model: appModel

            delegate: Item {
                width: list.width
                height: matches ? rowHeight : 0
                visible: matches

                readonly property int rowHeight: Math.round(Kirigami.Units.gridUnit * 2.4)
                readonly property bool matches: {
                    var q = searchField.text.toLowerCase()
                    if (q === "")
                        return true
                    return String(model.display || model.name || "").toLowerCase().indexOf(q) >= 0
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 4
                    color: rowMouse.containsMouse
                        ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.25)
                        : "transparent"
                }

                Kirigami.Icon {
                    id: rowIcon
                    width: Math.round(Kirigami.Units.iconSizes.medium)
                    height: width
                    anchors {
                        left: parent.left
                        leftMargin: 8
                        verticalCenter: parent.verticalCenter
                    }
                    source: model.decoration || model.icon || ""
                    fallback: "application-x-executable"
                }

                PlasmaComponents.Label {
                    anchors {
                        left: rowIcon.right
                        leftMargin: 8
                        right: parent.right
                        rightMargin: 8
                        verticalCenter: parent.verticalCenter
                    }
                    text: model.display || model.name || ""
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (popup)
                            popup.pickApp(model.favoriteId,
                                          model.display || model.name || "",
                                          model.decoration || model.icon || "")
                    }
                }
            }
        }
    }
}
