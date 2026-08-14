# Window Tiles

一个仿 Windows 开始菜单磁贴的 KDE Plasma 6 状态栏插件（Plasmoid）。

点击面板上的图标会弹出一个下拉窗口，窗口内以“磁贴”形式展示你收藏的应用：

- **单击**磁贴 → 打开对应软件；
- **长按左键**（约 0.5 秒）→ 选中并拖拽，改变磁贴位置；
- **右键**磁贴 → 调整大小（标准 / 中等）或移除；
- 磁贴有两种大小：**标准**（1×1）与**中等**（2×2，占 4 个标准磁贴面积）；
- 磁贴每行排 3 个（标准大小），组成一组，可多行排布；
- 点击时有按压缩放 + 高亮闪白动画的“命中反馈”。

## 目录结构

```
KDE_Window_Tiles/
├── metadata.json                     # 插件元数据（Plasma/Applet）
└── contents/
    ├── config/
    │   └── main.xml                  # 配置项：磁贴 JSON、列数
    └── ui/
        ├── main.qml                  # 根组件：数据模型 / 布局 / 启动 / 持久化
        ├── TilePopup.qml             # 弹出窗口：网格、拖拽、右键菜单、应用选择器
        ├── Tile.qml                  # 单个磁贴：命中反馈、单击启动、长按拖拽
        └── AppPicker.qml             # 应用选择器（搜索已安装应用）
```

## 安装

```bash
# 方式一：kpackagetool6（推荐）
kpackagetool6 -t Plasma/Applet -i KDE_Window_Tiles

# 方式二：手动拷贝到用户目录
mkdir -p ~/.local/share/plasma/plasmoids
cp -r KDE_Window_Tiles ~/.local/share/plasma/plasmoids/org.kde.plasma.windowtiles
```

安装后在面板右键 → “添加组件” → 搜索 “Window Tiles” 添加，或重启 `plasmashell`：

```bash
systemctl --user restart plasma-plasmashell.service
```

## 使用

1. 点击面板上的开始图标，弹出磁贴窗口。
2. 点击右上角 **“添加磁贴”**，在搜索框里查找应用，点击即可加入（默认标准大小）；
   **“添加分组”** 则会在棋盘空格处加一个分组标题（宽 3 个标准磁贴）。
3. **分组标题**：单击标题可直接**重命名**（回车/失焦保存，Esc 取消）；长按可**拖动**换位置；
   悬停时右上角 **×** 删除分组（删除只移除标题，磁贴留在原地）。
4. **悬停磁贴**，右上角出现两个小按钮：**放大/缩小**（标准 ↔ 中等，中等占 2×2 四格）、**×**（移除）；
   右键磁贴也有同样的大小/移除菜单。
5. **长按左键约 0.5 秒** 拖动磁贴/分组标题：幽灵按格子吸附移动，目标格显示绿框（可放置）或红框（被占用，
   包括分组标题占用的行）；松手后**留在松手的位置**（自由放置，允许留空），所有修改自动保存。

## 实现要点 / 技术选型

- **面板 + 弹出窗口**：`PlasmoidItem` 的 `compactRepresentation`（面板按钮，点击切换 `expanded`）与
  `fullRepresentation`（下拉窗口），遵循 Plasma 6 标准协议。
- **应用枚举与启动**：使用 Plasma 自带的 `org.kde.plasma.private.kicker` `Kicker.RootModel`
  （`showAllApps: true`），再通过 `rootModel.modelForRow(0)` 取到扁平的“全部应用”子模型——
  这是枚举**所有**已安装应用的正确方式（直接 `Kicker.AppsModel` 只会列出顶层分类，不含应用本身）。
  每个应用条目提供 `display`（名称）、`decoration`（图标名）、`favoriteId`（稳定的存储 id）。
  启动走子模型的 `trigger(row, "", null)`。
- **图标渲染**：`Kirigami.Icon`，保存图标**名称**而非位图，主题切换后自动跟随。
- **图标取色背景**：每个磁贴渲染后用 `grabToImage` 抓取图标快照，隐藏 `Canvas` +
  `getImageData` 平均不透明像素得到主色，再做轻微饱和度提升，作为磁贴背景色
  （文字按背景亮度自动切换黑/白）。图标加载失败或抓取为空时回退到中性主题背景。
- **自由放置网格**：棋盘默认 **4 列 × 5 行**（可在插件设置里改为 2–20 列 × 2–20 行），
  每个磁贴保存自己的格子坐标（`cellX/cellY`），标准大小占 1×1、中等大小占 2×2。
  不做自动排布，磁贴停在松手的位置，允许留空；超过 6×6 格的棋盘自动滚动。
- **分组标题**：标题在棋盘上占 **3 列 × 1 行**（一行 = 一个标准磁贴高度），文字渲染在
  这一行的上半部分——视觉上低于一个磁贴高度，但网格仍按整行对齐，不会破坏磁贴布局；
  标题同样参与占用检测（磁贴不能拖到标题行上），单击重命名、长按拖动、悬停删除。
- **长按拖拽**：`MouseArea.onPressAndHold` 触发（并用独立 `Timer` 兜底判断“长按”，避免微动导致
  误判成点击而误启动）；幽灵磁贴按格子吸附，绿/红框提示目标格是否可放置；
  松手时 `placeTile()` 校验占用后落位。拖拽期间禁用 `Flickable.interactive`，防止滚动抢走鼠标事件。
- **持久化**：磁贴列表（含格子坐标）序列化为 JSON 字符串写入 `Plasmoid.configuration.tilesJson`
  并调用 `writeConfig()`；启动时 `loadTiles()` 反序列化还原。

## 可行性结论

需求均可在 **纯 QML（无 C++ 编译）** 下实现，可行性高：

| 需求 | 结论 | 依赖 |
| --- | --- | --- |
| 状态栏插件 + 点击弹出窗口 | 可行 | `PlasmoidItem` compact/fullRepresentation |
| 从系统应用图标添加磁贴 | 可行 | `Kicker.AppsModel`（Plasma 自带） |
| 两种大小（中等 = 4×标准面积） | 可行 | 自定义网格布局 |
| 3 个一行成组、可多行 | 可行 | 同上 |
| 长按拖拽改位置 / 单击启动 | 可行 | `MouseArea` pressAndHold + `trigger()` |
| 点击命中反馈 | 可行 | 缩放 + 颜色高亮 + 白色闪动动画 |

## 已知限制 / 后续可扩展

- 当前为“纯磁贴”网格，未做分组标签（可后续在数据模型里加 `group` 字段）。
- 应用图标颜色暂为统一的半透明主题色；可后续按应用做取色贴片（类似 Windows 的彩色磁贴）。
- 磁贴数据以 JSON 存入配置，未提供图形化配置界面（列数可通过编辑 `appletsrc` 或后续加
  `ConfigGeneral.qml` 调整）。
- 若应用在添加磁贴后被卸载，点击该磁贴会给出控制台警告并关闭弹窗（不会崩溃）。

## 许可证

GPL-3.0-or-later
