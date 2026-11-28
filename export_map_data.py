#!/usr/bin/env python3
"""Export readable summaries of RMXP map, event, tile, and tileset data."""
from __future__ import annotations

import csv
import json
import re
import struct
from pathlib import Path

import export_enemy_catalog as marshal_source


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
OUT = ROOT / "地图数据导出"

COMMAND_NAMES = {
    0: "结束/空指令", 101: "显示文字", 401: "文字内容", 108: "注释",
    408: "注释续行", 111: "条件分歧", 112: "循环", 113: "循环中断",
    115: "事件中止", 117: "调用公共事件", 121: "操作开关", 122: "操作变量",
    123: "操作独立开关", 125: "操作金钱", 126: "操作物品", 127: "操作武器",
    128: "操作防具", 129: "更改队伍", 201: "场所移动", 202: "设置事件位置",
    203: "地图滚动", 204: "更改地图设置", 205: "更改迷宫设置", 206: "更改透明状态",
    207: "更改显示状态", 208: "更改移动速度", 209: "移动路线设置",
    210: "等待移动结束", 221: "淡入", 222: "淡出", 223: "更改画面色调",
    224: "画面闪烁", 225: "画面震动", 231: "显示图片", 232: "移动图片",
    235: "图片消失", 241: "播放BGM", 242: "淡出BGM", 245: "播放BGS",
    246: "淡出BGS", 250: "播放音效", 302: "商店处理", 303: "输入名称",
    311: "更改HP", 312: "更改SP", 313: "更改状态", 314: "完全恢复",
    315: "更改经验值", 316: "更改等级", 317: "更改能力值", 318: "更改技能",
    320: "更改角色名称", 322: "更改角色图像", 331: "更改敌人HP",
    332: "更改敌人SP", 333: "更改敌人状态", 334: "敌人完全恢复",
    335: "敌人出现", 336: "敌人变身", 337: "显示动画", 338: "伤害处理",
    339: "战斗行动", 340: "战斗中断", 351: "菜单画面", 352: "存档画面",
    353: "游戏结束画面", 354: "返回标题画面", 355: "脚本", 401: "文字内容",
    402: "选择分支", 403: "取消分支", 404: "分支结束", 411: "否则",
    412: "条件分歧结束", 413: "循环结束", 605: "商店商品续行",
    655: "脚本续行",
}


def value(obj, key, default=None):
    if not isinstance(obj, dict):
        return default
    return marshal_source.val(obj.get(key, default))


def hash_items(obj):
    if isinstance(obj, dict) and isinstance(obj.get("__hash__"), list):
        return obj["__hash__"]
    if isinstance(obj, list):
        return list(enumerate(obj))
    return []


def json_text(obj) -> str:
    return json.dumps(marshal_source.plain(obj), ensure_ascii=False, separators=(",", ":"))


def csv_write(path: Path, fields: list[str], rows: list[dict]) -> None:
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def decode_table(obj):
    """Return (dimensions, values) for an RGSS Table, or an explanatory error."""
    if not isinstance(obj, dict) or obj.get("__class__") != "Table":
        return None, None, "不是 RGSS Table"
    try:
        raw = bytes.fromhex(obj.get("__user_data_hex__", ""))
        if len(raw) < 20:
            return None, None, "Table 数据短于 20 字节头"
        dim, x_size, y_size, z_size, count = struct.unpack_from("<5I", raw, 0)
        if dim not in (1, 2, 3):
            return None, None, f"不支持的维数 {dim}"
        if 20 + count * 2 != len(raw):
            return None, None, f"长度不符：count={count}, bytes={len(raw)}"
        expected = x_size * y_size * z_size
        if expected != count:
            return None, None, f"尺寸不符：{x_size}x{y_size}x{z_size}!={count}"
        values = struct.unpack_from("<" + "h" * count, raw, 20) if count else ()
        return (dim, x_size, y_size, z_size), values, ""
    except (ValueError, struct.error) as exc:
        return None, None, f"Table 解析失败：{exc}"


def table_at(values, dims, x: int, y: int = 0, z: int = 0) -> int:
    _, x_size, y_size, _ = dims
    return values[x + x_size * y + x_size * y_size * z]


def audio_summary(obj) -> str:
    if not isinstance(obj, dict):
        return json_text(obj)
    return json_text({key.lstrip("@"): val for key, val in obj.items() if not key.startswith("__")})


def main() -> None:
    OUT.mkdir(exist_ok=True)
    map_infos_data = marshal_source.load_rx(DATA / "MapInfos.rxdata")
    map_infos = {}
    for map_id, info in hash_items(map_infos_data):
        if isinstance(map_id, int) and isinstance(info, dict):
            map_infos[map_id] = info

    map_rows = []
    event_rows = []
    page_rows = []
    command_rows = []
    tile_rows = []
    map_files = sorted(
        (p for p in DATA.glob("Map*.rxdata") if re.fullmatch(r"Map\d+\.rxdata", p.name)),
        key=lambda p: int(re.fullmatch(r"Map(\d+)\.rxdata", p.name).group(1)),
    )

    for path in map_files:
        match = re.fullmatch(r"Map(\d+)\.rxdata", path.name)
        if not match:
            continue
        map_id = int(match.group(1))
        info = map_infos.get(map_id, {})
        map_name = str(value(info, "@name", ""))
        map_data = marshal_source.load_rx(path)
        events = hash_items(map_data.get("@events", {})) if isinstance(map_data, dict) else []
        event_count = page_count = command_count = 0

        dims, tile_values, tile_error = decode_table(map_data.get("@data") if isinstance(map_data, dict) else None)
        nonzero_tiles = 0
        if dims and tile_values is not None:
            _, width, height, layers = dims
            for z in range(layers):
                for y in range(height):
                    for x in range(width):
                        tile_id = table_at(tile_values, dims, x, y, z)
                        if tile_id == 0:
                            continue
                        nonzero_tiles += 1
                        tile_rows.append({"地图ID": map_id, "地图名": map_name, "图块集ID": value(map_data, "@tileset_id", ""),
                                          "X": x, "Y": y, "层": z, "图块ID": tile_id})

        for event_id, event in sorted(events, key=lambda pair: pair[0] if isinstance(pair[0], int) else -1):
            if not isinstance(event, dict):
                continue
            event_count += 1
            event_name = str(value(event, "@name", ""))
            pages = event.get("@pages", []) or []
            event_rows.append({"地图ID": map_id, "地图名": map_name, "事件ID": event_id, "事件名": event_name,
                               "X": value(event, "@x", ""), "Y": value(event, "@y", ""), "页面数": len(pages)})
            for page_index, page in enumerate(pages, 1):
                if not isinstance(page, dict):
                    continue
                commands = page.get("@list", []) or []
                page_count += 1
                page_rows.append({"地图ID": map_id, "地图名": map_name, "事件ID": event_id, "事件名": event_name,
                                  "页面": page_index, "出现条件": json_text(page.get("@condition", {})),
                                  "触发方式": value(page, "@trigger", ""), "角色图像": json_text(page.get("@graphic", {})),
                                  "移动类型": value(page, "@move_type", ""), "移动速度": value(page, "@move_speed", ""),
                                  "移动频度": value(page, "@move_frequency", ""), "穿透": value(page, "@through", ""),
                                  "常时置顶": value(page, "@always_on_top", ""), "指令数": len(commands)})
                for command_index, command in enumerate(commands):
                    if not isinstance(command, dict):
                        continue
                    command_count += 1
                    code = value(command, "@code", "")
                    params = command.get("@parameters", []) or []
                    first = params[0] if params else ""
                    command_rows.append({
                        "地图ID": map_id, "地图名": map_name, "事件ID": event_id, "事件名": event_name,
                        "页面": page_index, "指令序号": command_index, "缩进": value(command, "@indent", ""),
                        "指令码": code, "指令类型": COMMAND_NAMES.get(code, f"RMXP 指令 {code}"),
                        "字符串原文": first if isinstance(first, str) else "",
                        "参数JSON": json_text(params),
                    })

        map_rows.append({
            "地图ID": map_id, "地图名": map_name, "父地图ID": value(info, "@parent_id", ""),
            "编辑器顺序": value(info, "@order", ""), "展开状态": value(info, "@expanded", ""),
            "图块集ID": value(map_data, "@tileset_id", ""), "宽": value(map_data, "@width", ""),
            "高": value(map_data, "@height", ""), "事件数": event_count, "事件页面数": page_count,
            "事件指令数": command_count, "非空图块层单元数": nonzero_tiles,
            "遇敌步数": value(map_data, "@encounter_step", ""),
            "遇敌列表JSON": json_text(map_data.get("@encounter_list", [])),
            "BGM_JSON": audio_summary(map_data.get("@bgm", {})), "BGM自动播放": value(map_data, "@autoplay_bgm", ""),
            "BGS_JSON": audio_summary(map_data.get("@bgs", {})), "BGS自动播放": value(map_data, "@autoplay_bgs", ""),
            "图层Table解析": tile_error,
        })

    tilesets = marshal_source.load_rx(DATA / "Tilesets.rxdata")
    tileset_rows = []
    tile_property_rows = []
    for tileset_id, tileset in enumerate(tilesets or []):
        if not isinstance(tileset, dict):
            continue
        if tileset_id == 0:
            continue
        terrain_dims, terrain_values, terrain_error = decode_table(tileset.get("@terrain_tags"))
        priority_dims, priority_values, priority_error = decode_table(tileset.get("@priorities"))
        passage_dims, passage_values, passage_error = decode_table(tileset.get("@passages"))
        sizes = [d[1] for d in (terrain_dims, priority_dims, passage_dims) if d]
        max_tiles = max(sizes, default=0)
        autotiles = tileset.get("@autotile_names", []) or []
        tileset_rows.append({
            "图块集ID": tileset_id, "名称": value(tileset, "@name", ""), "图块文件": value(tileset, "@tileset_name", ""),
            "自动图块文件JSON": json_text(autotiles), "战斗背景": value(tileset, "@battleback_name", ""),
            "全景背景": value(tileset, "@panorama_name", ""), "迷雾图片": value(tileset, "@fog_name", ""),
            "地形表解析": terrain_error, "优先级表解析": priority_error, "通行表解析": passage_error,
        })
        for tile_id in range(max_tiles):
            terrain = table_at(terrain_values, terrain_dims, tile_id) if terrain_dims and tile_id < terrain_dims[1] else 0
            priority = table_at(priority_values, priority_dims, tile_id) if priority_dims and tile_id < priority_dims[1] else 0
            passage = table_at(passage_values, passage_dims, tile_id) if passage_dims and tile_id < passage_dims[1] else 0
            if terrain == 0 and priority == 0 and passage == 0:
                continue
            tile_property_rows.append({"图块集ID": tileset_id, "图块集名称": value(tileset, "@name", ""),
                                       "图块文件": value(tileset, "@tileset_name", ""), "图块ID": tile_id,
                                       "地形标记": terrain, "优先级": priority, "通行标记": passage,
                                       "通行二进制": format(passage & 0xFFFF, "016b")})

    csv_write(OUT / "地图概览.csv", list(map_rows[0]) if map_rows else [], map_rows)
    csv_write(OUT / "地图事件.csv", ["地图ID", "地图名", "事件ID", "事件名", "X", "Y", "页面数"], event_rows)
    csv_write(OUT / "地图事件页面.csv", ["地图ID", "地图名", "事件ID", "事件名", "页面", "出现条件", "触发方式",
                                            "角色图像", "移动类型", "移动速度", "移动频度", "穿透", "常时置顶", "指令数"], page_rows)
    csv_write(OUT / "地图事件指令.csv", ["地图ID", "地图名", "事件ID", "事件名", "页面", "指令序号", "缩进",
                                            "指令码", "指令类型", "字符串原文", "参数JSON"], command_rows)
    csv_write(OUT / "地图图块.csv", ["地图ID", "地图名", "图块集ID", "X", "Y", "层", "图块ID"], tile_rows)
    csv_write(OUT / "图块集.csv", list(tileset_rows[0]) if tileset_rows else [], tileset_rows)
    csv_write(OUT / "图块属性.csv", ["图块集ID", "图块集名称", "图块文件", "图块ID", "地形标记", "优先级", "通行标记", "通行二进制"], tile_property_rows)

    readme = (
        "# RMXP 地图数据导出\n\n"
        "由根目录 `export_map_data.py` 从 `Data/MapXXX.rxdata`、`MapInfos.rxdata` 和 `Tilesets.rxdata` 只读解析生成；不通过 RMXP 编辑器，也不修改原始数据。\n\n"
        "- `地图概览.csv`：地图层级、尺寸、图块集、背景音、遇敌设置，以及事件/图块数量。\n"
        "- `地图事件.csv`：地图事件名称与坐标。\n"
        "- `地图事件页面.csv`：每页的出现条件、触发方式、图像和移动属性。\n"
        "- `地图事件指令.csv`：页面指令序列；指令参数完整保存在 JSON 字段，脚本、注释和对话行另列原文。355/655 通常为事件脚本行，技能参数字符串可在此筛选。\n"
        "- `地图图块.csv`：地图 Table 中所有非零图块层单元，保留 X/Y/层/图块 ID。\n"
        "- `图块集.csv`、`图块属性.csv`：图块集文件及每个图块的地形标记、优先级、通行标记。通行标记按 16 位原值导出，二进制列供进一步解释方向位。\n\n"
        "解析器沿用 `export_enemy_catalog.py` 中项目专用的 Ruby Marshal 4.8 子集实现；本次已对全部地图文件逐个读取。未知指令码仍保留数值与原始参数。导出是静态数据快照，不执行 RGSS 脚本，也不推断条件分歧在运行时的结果。\n"
    )
    (OUT / "导出说明.md").write_text(readme, encoding="utf-8")
    print(json.dumps({"maps": len(map_rows), "events": len(event_rows), "pages": len(page_rows),
                      "commands": len(command_rows), "nonzero_tiles": len(tile_rows),
                      "tilesets": len(tileset_rows), "tile_properties": len(tile_property_rows),
                      "out": str(OUT)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
