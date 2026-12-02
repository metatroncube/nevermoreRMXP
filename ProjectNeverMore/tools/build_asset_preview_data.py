#!/usr/bin/env python3
"""Build a traceable, Godot-ready sprite preview catalog from existing RMXP exports."""

from __future__ import annotations

import csv
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
OUTPUT = PROJECT / "data" / "rmxp_asset_preview_catalog.json"
PREVIEW_MAP_ID = 7
PREVIEW_ENEMY_EVENT_IDS = (2, 5)


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def main() -> None:
    object_refs = read_csv(ROOT / "原项目素材引用映射" / "对象素材引用.csv")
    actor_ref = next(
        row for row in object_refs
        if row["对象类型"] == "Actor"
        and row["对象ID"] == "1"
        and row["字段"] == "@character_name"
        and row["匹配状态"] == "matched"
    )
    actor_source = actor_ref["素材相对路径"]
    actor_asset_path = "res://assets/" + actor_source.replace("\\", "/")
    if not (PROJECT / "assets" / actor_source).is_file():
        raise FileNotFoundError(PROJECT / "assets" / actor_source)

    map_events = {
        row["事件ID"]: row
        for row in read_csv(ROOT / "地图数据导出" / "地图事件.csv")
        if row["地图ID"] == str(PREVIEW_MAP_ID)
    }
    enemy_rows = [
        row for row in read_csv(ROOT / "原项目素材引用映射" / "敌人地图角色形象映射.csv")
        if row["地图ID"] == str(PREVIEW_MAP_ID)
        and row["事件ID"] in {str(event_id) for event_id in PREVIEW_ENEMY_EVENT_IDS}
        and row["角色素材匹配状态"] == "matched"
    ]
    enemies = []
    for row in enemy_rows:
        event = map_events.get(row["事件ID"])
        if event is None:
            raise ValueError(f"Map event {PREVIEW_MAP_ID}:{row['事件ID']} is missing")
        asset_relative = "Graphics/" + row["角色素材路径"].replace("\\", "/")
        asset_file = PROJECT / "assets" / asset_relative
        if not asset_file.is_file():
            raise FileNotFoundError(asset_file)
        enemies.append({
            "legacy_enemy_id": int(row["敌人ID"]),
            "name": row["敌人名"],
            "legacy_map_id": int(row["地图ID"]),
            "legacy_event_id": int(row["事件ID"]),
            "event_name": row["事件名"],
            "cell": [int(event["X"]), int(event["Y"])],
            "source_export": "原项目素材引用映射/敌人地图角色形象映射.csv",
            "source_asset": asset_relative,
            "asset_path": "res://assets/" + asset_relative,
            "sprite_row": int(row["精灵表形象行"]),
            "frame_columns": int(row["精灵表列数"]),
            "frame_rows": int(row["精灵表行数"]),
            "mapping_source": row["映射来源"],
        })
    if not enemies:
        raise ValueError("No matched enemy sprites for the preview map/events")

    map_data = json.loads((PROJECT / "data" / "rmxp_xp_autotile_demo.json").read_text(encoding="utf-8"))
    preview_map = next(
        item for item in map_data["maps"] if item["legacy_map_id"] == PREVIEW_MAP_ID
    )
    data = {
        "schema_version": 1,
        "description": "Godot preview catalog; source PNGs remain unchanged and are referenced in place.",
        "preview_map_id": PREVIEW_MAP_ID,
        "map_data_path": "res://data/rmxp_xp_autotile_demo.json",
        "sprite_frames_factory": "res://scripts/rmxp_sprite_frames.gd",
        "frame_cycle": [0, 1, 2, 1],
        "direction_rows": {"down": 0, "left": 1, "right": 2, "up": 3},
        "player": {
            "legacy_actor_id": int(actor_ref["对象ID"]),
            "name": actor_ref["对象名称"],
            "source_export": "原项目素材引用映射/对象素材引用.csv",
            "source_field": actor_ref["字段"],
            "source_asset": actor_source,
            "asset_path": actor_asset_path,
            "cell": [12, 6],
            "position_note": "展示位置为预览布局；图像引用来自Actor数据库映射。",
            "frame_columns": 4,
            "frame_rows": 4,
        },
        "enemies": enemies,
        "map": {
            "legacy_map_id": PREVIEW_MAP_ID,
            "name": preview_map["name"],
            "tileset_id": preview_map["tileset_id"],
            "tileset_asset": preview_map["tileset_asset"],
            "tileset_source_export": "地图数据导出/图块集.csv",
            "autotile_source_rule": "Tile ID = 48 + autotile_slot * 48 + shape; source layout is stored in rmxp_xp_autotile_mapping.json.",
            "static_tile_source_rule": "Tile ID >= 384; source atlas cell = (tile_id - 384) in an 8-column, 32px grid.",
            "size_cells": preview_map["size_cells"],
            "tile_size_px": preview_map["tile_size_px"],
        },
    }
    OUTPUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {OUTPUT.relative_to(ROOT)} ({len(enemies)} mapped enemies on map {PREVIEW_MAP_ID})")


if __name__ == "__main__":
    main()
