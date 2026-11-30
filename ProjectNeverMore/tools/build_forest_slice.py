#!/usr/bin/env python3
"""Build a small, traceable Godot data slice from the existing RMXP exports."""

from __future__ import annotations

import csv
import json
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
OUT = PROJECT / "data" / "forest_slice.json"
MAP_IDS = {7, 9, 10, 11}


def rows(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def integer(value: str | None, default: int = 0) -> int:
    try:
        return int(value or default)
    except (TypeError, ValueError):
        return default


def main() -> None:
    map_rows = {integer(r["地图ID"]): r for r in rows(ROOT / "地图数据导出" / "地图概览.csv")}
    event_rows = rows(ROOT / "地图数据导出" / "地图事件.csv")
    tile_rows = rows(ROOT / "地图数据导出" / "地图图块.csv")
    tile_properties = rows(ROOT / "地图数据导出" / "图块属性.csv")
    command_rows = rows(ROOT / "地图数据导出" / "地图事件指令.csv")
    enemy_rows = {integer(r["怪物ID"]): r for r in rows(ROOT / "敌人数据导出" / "敌人基础属性.csv")}
    appearance_rows = rows(ROOT / "原项目素材引用映射" / "敌人地图角色形象映射.csv")

    events_by_map: dict[int, dict[int, dict[str, str]]] = defaultdict(dict)
    for event in event_rows:
        map_id = integer(event["地图ID"])
        if map_id in MAP_IDS:
            events_by_map[map_id][integer(event["事件ID"])] = event

    appearance_by_event: dict[tuple[int, int], dict[str, str]] = {}
    for appearance in appearance_rows:
        key = (integer(appearance["地图ID"]), integer(appearance["事件ID"]))
        if key not in appearance_by_event:
            appearance_by_event[key] = appearance

    properties = {
        (integer(r["图块集ID"]), integer(r["图块ID"])): {
            "passage": integer(r["通行标记"]),
            "priority": integer(r["优先级"]),
        }
        for r in tile_properties
    }

    tiles_by_map: dict[int, list[dict[str, str]]] = defaultdict(list)
    for tile in tile_rows:
        map_id = integer(tile["地图ID"])
        if map_id in MAP_IDS:
            tiles_by_map[map_id].append(tile)

    transfers: dict[int, list[dict]] = defaultdict(list)
    for command in command_rows:
        map_id = integer(command["地图ID"])
        if map_id not in MAP_IDS or integer(command["指令码"]) != 201:
            continue
        try:
            args = json.loads(command["参数JSON"])
        except (json.JSONDecodeError, TypeError):
            continue
        if len(args) < 4 or integer(str(args[1])) not in MAP_IDS:
            continue
        event_id = integer(command["事件ID"])
        event = events_by_map[map_id].get(event_id)
        if event is None:
            continue
        transfer = {
            "event_id": event_id,
            "cell": [integer(event["X"]), integer(event["Y"])],
            "target_map_id": integer(str(args[1])),
            "target_cell": [integer(str(args[2])), integer(str(args[3]))],
            "source_command": integer(command["指令序号"]),
        }
        if transfer not in transfers[map_id]:
            transfers[map_id].append(transfer)

    output_maps = []
    for map_id in sorted(MAP_IDS):
        source = map_rows[map_id]
        tileset_id = integer(source["图块集ID"])
        width, height = integer(source["宽"]), integer(source["高"])
        blocked: set[tuple[int, int]] = set()
        stack_by_cell: dict[tuple[int, int], list[int]] = defaultdict(list)
        terrain_by_cell: dict[tuple[int, int], int] = {}
        for tile in tiles_by_map[map_id]:
            x, y, tile_id = integer(tile["X"]), integer(tile["Y"]), integer(tile["图块ID"])
            stack_by_cell[(x, y)].append(tile_id)
            if integer(tile["层"]) == 0:
                terrain_by_cell[(x, y)] = tile_id
        for (x, y), stack in stack_by_cell.items():
            if any(properties.get((tileset_id, tile_id), {}).get("passage", 0) == 15 for tile_id in stack):
                blocked.add((x, y))

        transfers_for_map = transfers[map_id]
        reserved = {tuple(t["cell"]) for t in transfers_for_map}
        entities = []
        enemy_count = 0
        pickup_count = 0
        for event_id, event in sorted(events_by_map[map_id].items()):
            name = event["事件名"]
            x, y = integer(event["X"]), integer(event["Y"])
            if name.startswith("怪物") and enemy_count < 2:
                enemy_id = integer(name.removeprefix("怪物"))
                if enemy_id not in enemy_rows:
                    continue
                appearance = appearance_by_event.get((map_id, event_id), {})
                enemy = enemy_rows[enemy_id]
                entities.append({
                    "event_id": event_id,
                    "kind": "enemy",
                    "name": enemy["怪物名"],
                    "enemy_id": enemy_id,
                    "cell": [x, y],
                    "sprite": appearance.get("角色素材名", ""),
                    "sprite_row": integer(appearance.get("精灵表形象行", "0")),
                    "hp": max(1, integer(enemy.get("Load后生命") or enemy.get("基础生命"), 24)),
                    "attack": max(1, integer(enemy.get("Load后攻击") or enemy.get("基础攻击"), 4)),
                    "defense": max(0, integer(enemy.get("Load后防御") or enemy.get("基础防御"), 0)),
                    "source": f"Map{map_id}:event{event_id} ({name})",
                })
                enemy_count += 1
            elif name.startswith(("血瓶", "红宝石", "蓝宝石", "黄钥匙", "生命上限")) and pickup_count < 2:
                entities.append({
                    "event_id": event_id,
                    "kind": "pickup",
                    "name": name,
                    "cell": [x, y],
                    "source": f"Map{map_id}:event{event_id} ({name})",
                })
                pickup_count += 1

        # The original collision table has a few mismatches around events. Keep all
        # event/portal locations reachable in this demo while preserving other walls.
        walkable_points = reserved | {tuple(entity["cell"]) for entity in entities}
        blocked.difference_update(walkable_points)
        output_maps.append({
            "legacy_map_id": map_id,
            "name": source["地图名"],
            "width": width,
            "height": height,
            "tileset_id": tileset_id,
            "tileset_asset": "res://assets/Graphics/Tilesets/003-Forest01.png",
            "ground_asset": "res://assets/Graphics/Autotiles/010-G2_Ground01.png",
            "path_asset": "res://assets/Graphics/Autotiles/006-G_Road02.png",
            "tree_asset": "res://assets/Graphics/Autotiles/038-Tree03.png",
            "props_asset": "res://assets/Graphics/Tilesets/003-Forest01.png",
            "terrain_tiles": [
                [x, y, tile_id]
                for (x, y), tile_id in sorted(terrain_by_cell.items(), key=lambda item: (item[0][1], item[0][0]))
            ],
            "blocked_cells": [list(cell) for cell in sorted(blocked, key=lambda c: (c[1], c[0]))],
            "transfers": transfers_for_map,
            "entities": entities,
        })

    payload = {
        "schema_version": 1,
        "source": "RMXP exported CSV snapshot",
        "player": {"name": "贾斯汀", "hp": 100, "attack": 16, "defense": 4,
                   "sprite": "res://assets/Graphics/Characters/001-Fighter01.png"},
        "skills": [
            {
                "id": "forest_pulse",
                "legacy_id": None,
                "name": "林息",
                "target": "single_enemy",
                "focus_cost": 1,
                "effects": [{"type": "damage", "power": 6}],
            }
        ],
        "maps": output_maps,
        "slice_goal": {"type": "discover_map", "map_id": 11},
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {OUT.relative_to(ROOT)} with {len(output_maps)} maps")


if __name__ == "__main__":
    main()
