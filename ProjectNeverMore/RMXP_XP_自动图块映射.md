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

转换器读取仓库现有的 `地图数据导出/地图概览.csv`、`地图图块.csv` 和 `图块集.csv`，只写入本项目的两个 JSON 数据文件。地图 7、9、10、11 均为 20×15，Tileset ID 为 4（“暗的森林”）。四张地图共导出 1,828 个非空图块，实际使用了 51 种“自动图块槽位 + 形状”组合；全部 48 种形状均已提供映射。

- `data/rmxp_xp_autotile_mapping.json`：完整 48 形状到四个图集区域的映射。
- `data/rmxp_xp_autotile_demo.json`：地图 7、9、10、11 的三层图块 ID、槽位资源和解析异常清单。
- `tools/convert_rmxp_xp_autotile_demo.py`：从现有 CSV 重建上述数据。
- `scripts/rmxp_autotile_demo.gd` 与 `rmxp_autotile_demo.tscn`：可独立运行的地图图块演示；按 1–4 切换地图。

重新生成数据：

```powershell
python .\ProjectNeverMore\tools\convert_rmxp_xp_autotile_demo.py
```

在 Godot 项目中打开 `rmxp_autotile_demo.tscn`，运行当前场景即可查看。项目主场景设置不变。

## 无法确认与范围限制

- 这四张地图引用的自动图块图片均存在，尺寸为标准 `96×128`；水面图 `009-G2_Water01.png` 为 `384×128`，按四张横向 `96×128` 帧处理。导出的数据没有明确动画时长，因此演示使用 0.18 秒/帧的循环值，不代表已确认原游戏的精确播放节奏。
- 这四张地图没有使用 ID 384 及以上的普通 Tileset 图块；本转换器会将未来出现的非自动图块 ID 记录为无法转换项，而不是静默忽略。
- 转换只还原图块外观与三个图块层，不解释事件、通行/优先级、地形伤害、动画时序或地图碰撞。此演示不等同于完整 RMXP 地图运行时。
- `data/rmxp_xp_autotile_demo.json` 中的 `unresolved` 是对缺失素材、非标准源图尺寸、越界/重复图块和未支持 tile ID 的显式报告；本次四张地图的报告数量为 0。
