# RMXP XP 自动图块到 Godot 图集区域

## 转换规则

RMXP 自动图块 ID 按 48 个一组编码：

```text
slot  = (tile_id - 48) // 48
shape = (tile_id - 48) % 48
```

有效范围是 tile ID 48–383：7 个自动图块槽位，每个槽位 48 种形状。每张 XP 自动图块源图按 6×8 个 16×16 象限理解；一个 32×32 地图格由左上、右上、左下、右下四个象限拼成。映射表中的 `regions_px` 是源 PNG 内的 `[x, y, width, height]`，可直接交给 Godot `draw_texture_rect_region`，不需要生成裁剪图。

48 种形状的四象限坐标已放在 `data/rmxp_xp_autotile_mapping.json`。映射核对参考了 mkxp 的 XP 自动图块区域表及其按形状索引四个区域的用法：

- [mkxp `autotiles.cpp`](https://github.com/Ancurio/mkxp/blob/master/src/autotiles.cpp)
- [mkxp `tilemap.cpp`](https://github.com/Ancurio/mkxp/blob/master/src/tilemap.cpp)

Godot 演示使用 `draw_texture_rect_region` 直接读取现有 PNG，并按 16×16 象限绘制；不会剪裁、复制或覆盖 `assets/Graphics` 中的原素材。

## 已还原数据

转换器读取仓库现有的 `地图数据导出/地图概览.csv`、`地图图块.csv` 和 `图块集.csv`，只写入本项目的两个 JSON 数据文件。转换器现按 MapInfos 第一章根节点 130 自动取其 54 张后代地图，保留不同尺寸、Tileset、三层 Tile ID 与 Tileset 通行/优先级字段；全部 48 种形状均有映射。少数源地图使用空槽或尺寸未确认素材，详见 unresolved。

- `data/rmxp_xp_autotile_mapping.json`：完整 48 形状到四个图集区域的映射。
- `data/rmxp_xp_autotile_demo.json`：第一章 54 张地图的三层图块 ID、Tileset 图集、自动图块槽位、通行/优先级和解析异常清单。
- `data/rmxp_asset_preview_catalog.json`：地图 7 的角色/敌人素材路径、原始 ID、事件坐标和帧布局。
- `tools/convert_rmxp_xp_autotile_demo.py`：从现有 CSV 重建上述数据。
- `tools/build_asset_preview_data.py`：从角色素材映射、地图事件导出生成预览角色目录。
- `scripts/rmxp_sprite_frames.gd`：将 4×4 RMXP 字符图转换为 Godot `SpriteFrames`，方向行为下/左/右/上，行走帧循环为 0/1/2/1。
- `scripts/rmxp_autotile_demo.gd` 与 `rmxp_asset_preview.tscn`：可独立运行的完整图块和角色预览；按 1–4 切换地图。

完整第一章数据工作流请执行 `python -B .\ProjectNeverMore\tools\build_chapter1_demo.py`；地图预览目录可单独运行 `build_asset_preview_data.py`。

在 Godot 项目中打开 `rmxp_asset_preview.tscn`，运行当前场景即可查看。地图 7 会展示原 Actor ID 1 的角色图和两个按实际地图事件坐标放置的敌人动画；按 1–4 切换地图时角色预览隐藏。独立预览场景仍可单独运行；项目默认主场景是 `chapter1_full_demo.tscn`。

## 无法确认与范围限制

- 大部分地图自动图块引用标准 `96×128` 图片；水面图 `009-G2_Water01.png` 为 `384×128`，按四张横向 `96×128` 帧处理。第一章当前有 47 个未解析项，集中在地图56的空槽和地图130未确认的熔岩素材，不能按已还原地图声称。导出的数据没有明确动画时长，因此演示使用 0.18 秒/帧的循环值，不代表已确认原游戏的精确播放节奏。
- 普通 Tileset 图块 ID 384 及以上按 `(tile_id - 384)` 转成 8 列、32×32 单元图集区域，并检查Tileset源图范围；普通 Tileset 图块按该区间绘制，并以 8 列、32×32 单元映射。
- 转换只还原图块外观与三个图块层，不解释事件、通行/优先级、地形伤害、动画时序或地图碰撞。此演示不等同于完整 RMXP 地图运行时。
- SpriteFrames 为演示资源工厂运行时构造，不会复制、修改或裁剪源PNG；Actor 1 的地图位置是预览布局，敌人位置来自地图事件坐标。
- `data/rmxp_xp_autotile_demo.json` 中的 `unresolved` 是对缺失素材、非标准源图尺寸、越界/重复图块和未支持 tile ID 的显式报告；当前第一章报告数量为 47，未解析项被显式标记并以缺省色块显示。
