/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * ConfigGeneral — board size settings.
 */
import QtQuick
import QtQuick.Controls as Controls
import org.kde.kirigami as Kirigami
import org.kde.kcmutils

SimpleKCM {
    id: configItem

    property alias cfg_columns: columnsSpin.value
    property alias cfg_rows: rowsSpin.value

    Kirigami.FormLayout {
        Controls.SpinBox {
            id: columnsSpin
            Kirigami.FormData.label: i18n("列数（棋盘宽度，格）")
            from: 2
            to: 20
        }

        Controls.SpinBox {
            id: rowsSpin
            Kirigami.FormData.label: i18n("行数（棋盘高度，格）")
            from: 2
            to: 20
        }
    }
}
