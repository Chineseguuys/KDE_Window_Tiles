# Window Tiles

一个仿 Windows 开始菜单磁贴的 KDE Plasma 6 状态栏插件（Plasmoid）。

点击面板上的图标会弹出一个下拉窗口，窗口内以“磁贴”形式展示你收藏的应用：

- **单击**磁贴 → 打开对应软件；
- **长按左键**（约 0.5 秒）→ 选中并拖拽，改变磁贴位置；
- **右键**磁贴 → 调整大小（标准 / 中等）或移除；
- 磁贴有三种大小：**小**（2u，仅图标）、**标准**（4u）与**中等**（8u，4 倍标准面积）；
- 磁贴默认每行排 4 个（标准大小），可多行排布，行/列数可在设置里调整；
- 点击时有按压缩放 + 高亮闪白动画的“命中反馈”。

## 目录结构

```
KDE_Window_Tiles/
├── metadata.json                     # 插件元数据（Plasma/Applet）
└── contents/
    ├── config/
    │   ├── main.xml                  # 配置项：磁贴/分组 JSON、列数、行数、schemaVersion
    │   └── config.qml                # 配置页入口
    └── ui/
        ├── main.qml                  # 根组件：数据模型 / 布局 / 启动 / 持久化
        ├── TilePopup.qml             # 弹出窗口：网格、拖拽、右键菜单、应用选择器
        ├── Tile.qml                  # 单个磁贴：命中反馈、单击启动、长按拖拽
        ├── GroupLabel.qml            # 分组标题：重命名、拖拽、删除
        ├── AppPicker.qml             # 应用选择器（搜索已安装应用）
        └── ConfigGeneral.qml         # 棋盘行列数设置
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
4. **悬停磁贴**，右上角出现两个小按钮：**调整大小**（小 ↔ 标准 ↔ 中等循环）与 **×**（移除）；
   右键磁贴也有同样的大小/移除菜单。
5. **长按左键约 0.5 秒** 拖动磁贴/分组标题：幽灵按格子吸附移动，目标格显示绿框（可放置）或红框（被占用）；
   松手后**留在松手的位置**（自由放置，允许留空），所有修改自动保存。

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
- **自由放置网格**：棋盘默认 **4 列 × 5 行**（可在插件设置里改为 2–20 列 × 2–20 行）。
  垂直网格以**文本标签高度**为单位（`rowUnit`），水平网格以半个标准磁贴宽为单位（`colUnit = 2u`）；
  小磁贴占 1×2 个网格单位、标准磁贴占 2×4、中等磁贴占 4×8（即 2u / 4u / 8u 正方形）。
  不做自动排布，磁贴停在松手的位置，允许留空；初始视口最多显示 6×6 个标准磁贴面积，更大的棋盘自动滚动。
- **分组标题**：标题在棋盘上占 **3 个标准磁贴宽 × 1 个文本标签高度**（`groupWidth × 1`），
  与磁贴共用同一套网格坐标。标题不再独占整行——磁贴可以紧贴标题旁边或下方排布，
  占用检测统一为矩形重叠。标题单击重命名、长按拖动、悬停删除。
  **防重叠保证**：添加分组时若无空闲的 3 格宽位置会拒绝添加；加载旧数据或缩小棋盘导致标题与
  磁贴冲突时，会自动把标题挪到空闲位置，实在没位置则丢弃标题，保证标题不与磁贴重叠。
- **长按拖拽**：`MouseArea.onPressAndHold` 触发（并用独立 `Timer` 兜底判断“长按”，避免微动导致
  误判成点击而误启动）；幽灵磁贴按格子吸附，绿/红框提示目标格是否可放置；
  松手时 `placeTile()` 校验占用后落位。拖拽期间禁用 `Flickable.interactive`，防止滚动抢走鼠标事件。
- **持久化**：磁贴/分组列表（含格子坐标）序列化为 JSON 字符串写入 `Plasmoid.configuration.tilesJson` /
  `groupsJson` 并调用 `writeConfig()`；启动时 `loadTiles()` 反序列化还原。`schemaVersion` 用于
  把旧的“磁贴行”坐标自动迁移为新的“文本标签高度”坐标（`y × 4`）。

## 可行性结论

需求均可在 **纯 QML（无 C++ 编译）** 下实现，可行性高：

| 需求 | 结论 | 依赖 |
| --- | --- | --- |
| 状态栏插件 + 点击弹出窗口 | 可行 | `PlasmoidItem` compact/fullRepresentation |
| 从系统应用图标添加磁贴 | 可行 | `Kicker.AppsModel`（Plasma 自带） |
| 三种大小（小 / 标准 / 中等） | 可行 | 自定义网格布局 |
| 默认 4 列成组、可多行 | 可行 | 同上 || 长按拖拽改位置 / 单击启动 | 可行 | `MouseArea` pressAndHold + `trigger()` |
| 点击命中反馈 | 可行 | 缩放 + 颜色高亮 + 白色闪动动画 |

## 已知限制 / 后续可扩展

- 缩小棋盘行列数时，`normalizePositions()` 只做 clamp，不会自动解决磁贴之间的重叠（加载旧数据、
  手动拖拽、满盘保护均已处理；clamp 造成的边缘重叠仍可能发生）。
- 磁贴纵向无间距（横向保留间距），纵向视觉更紧凑。
- 若应用在添加磁贴后被卸载，点击该磁贴会给出控制台警告并关闭弹窗（不会崩溃）。

# 截图
![screenshot1](./images/ScreenShot_20260816_234530.png)

## 许可证

GPL-3.0-or-later
