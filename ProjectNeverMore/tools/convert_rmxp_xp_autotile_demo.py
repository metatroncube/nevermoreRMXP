#!/usr/bin/env python3
"""Convert all maps under the first-chapter MapInfos subtree to Godot atlas regions."""

from __future__ import annotations

import csv
import json
import struct
from collections import Counter
from pathlib import Path
from rmxp_chapter import chapter_map_ids


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
MAP_IDS = chapter_map_ids(ROOT / "地图数据导出" / "地图概览.csv")
TILE_SIZE = 32
QUADRANT_SIZE = 16
AUTOTILE_BASE_ID = 48
AUTOTILE_SHAPE_COUNT = 48
AUTOTILE_SLOT_COUNT = 7

# Source cells are (column, row) in the XP 6x8 grid of 16x16 quadrants.
# Each row is ordered top-left, top-right, bottom-left, bottom-right.
XP_SHAPE_QUADRANTS: tuple[tuple[tuple[int, int], ...], ...] = (
    ((2, 4), (3, 4), (2, 5), (3, 5)),
    ((4, 0), (3, 4), (2, 5), (3, 5)),
    ((2, 4), (5, 0), (2, 5), (3, 5)),
    ((4, 0), (5, 0), (2, 5), (3, 5)),
    ((2, 4), (3, 4), (2, 5), (5, 1)),
    ((4, 0), (3, 4), (2, 5), (5, 1)),
    ((2, 4), (5, 0), (2, 5), (5, 1)),
    ((4, 0), (5, 0), (2, 5), (5, 1)),
    ((2, 4), (3, 4), (4, 1), (3, 5)),
    ((4, 0), (3, 4), (4, 1), (3, 5)),
    ((2, 4), (5, 0), (4, 1), (3, 5)),
    ((4, 0), (5, 0), (4, 1), (3, 5)),
    ((2, 4), (3, 4), (4, 1), (5, 1)),
    ((4, 0), (3, 4), (4, 1), (5, 1)),
    ((2, 4), (5, 0), (4, 1), (5, 1)),
    ((4, 0), (5, 0), (4, 1), (5, 1)),
    ((0, 4), (1, 4), (0, 5), (1, 5)),
    ((0, 4), (5, 0), (0, 5), (1, 5)),
    ((0, 4), (1, 4), (0, 5), (5, 1)),
    ((0, 4), (5, 0), (0, 5), (5, 1)),
    ((2, 2), (3, 2), (2, 3), (3, 3)),
    ((2, 2), (3, 2), (2, 3), (5, 1)),
    ((2, 2), (3, 2), (4, 1), (3, 3)),
    ((2, 2), (3, 2), (4, 1), (5, 1)),
    ((4, 4), (5, 4), (4, 5), (5, 5)),
    ((4, 4), (5, 4), (4, 1), (5, 5)),
    ((4, 0), (5, 4), (4, 5), (5, 5)),
    ((4, 0), (5, 4), (4, 1), (5, 5)),
    ((2, 6), (3, 6), (2, 7), (3, 7)),
    ((4, 0), (3, 6), (2, 7), (3, 7)),
    ((2, 6), (5, 0), (2, 7), (3, 7)),
    ((4, 0), (5, 0), (2, 7), (3, 7)),
    ((0, 4), (5, 4), (0, 5), (5, 5)),
    ((2, 2), (3, 2), (2, 7), (3, 7)),
    ((0, 2), (1, 2), (0, 3), (1, 3)),
    ((0, 2), (1, 2), (0, 3), (5, 1)),
    ((4, 2), (5, 2), (4, 3), (5, 3)),
    ((4, 2), (5, 2), (4, 1), (5, 3)),
    ((4, 6), (5, 6), (4, 7), (5, 7)),
    ((4, 0), (5, 6), (4, 7), (5, 7)),
    ((0, 6), (1, 6), (0, 7), (1, 7)),
    ((0, 6), (5, 0), (0, 7), (1, 7)),
    ((0, 2), (5, 2), (0, 3), (5, 3)),
    ((0, 2), (1, 2), (0, 7), (1, 7)),
    ((0, 6), (5, 6), (0, 7), (5, 7)),
    ((4, 2), (5, 2), (4, 7), (5, 7)),
    ((0, 2), (5, 2), (0, 7), (5, 7)),
    ((0, 0), (1, 0), (0, 1), (1, 1)),
)


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def png_dimensions(path: Path) -> tuple[int, int] | None:
    if not path.is_file():
        return None
    with path.open("rb") as stream:
        header = stream.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return struct.unpack(">II", header[16:24])


def source_rectangles(shape: int) -> list[list[int]]:
    if not 0 <= shape < AUTOTILE_SHAPE_COUNT:
        raise ValueError(f"Autotile shape out of range: {shape}")
    return [
        [column * QUADRANT_SIZE, row * QUADRANT_SIZE, QUADRANT_SIZE, QUADRANT_SIZE]
        for column, row in XP_SHAPE_QUADRANTS[shape]
    ]


def build_shape_regions() -> list[dict[str, object]]:
    if len(XP_SHAPE_QUADRANTS) != AUTOTILE_SHAPE_COUNT:
        raise ValueError("XP mapping must define exactly 48 shapes")
    for shape, quadrants in enumerate(XP_SHAPE_QUADRANTS):
        if len(quadrants) != 4 or any(
            not (0 <= column < 6 and 0 <= row < 8)
            for column, row in quadrants
        ):
            raise ValueError(f"Invalid atlas coordinates for shape {shape}")
    return [
        {"shape": shape, "regions_px": source_rectangles(shape)}
        for shape in range(AUTOTILE_SHAPE_COUNT)
    ]


def load_sources() -> tuple[list[dict[str, str]], list[dict[str, str]], list[dict[str, str]]]:
    exports = ROOT / "地图数据导出"
    return (
        read_csv(exports / "地图概览.csv"),
        read_csv(exports / "地图图块.csv"),
        read_csv(exports / "图块集.csv"),
    )


def main() -> None:
    map_rows, tile_rows, tileset_rows = load_sources()
    property_rows = read_csv(ROOT / "地图数据导出" / "图块属性.csv")
    maps_by_id = {int(row["地图ID"]): row for row in map_rows}
    tilesets_by_id = {int(row["图块集ID"]): row for row in tileset_rows}
    properties_by_tileset: dict[int, dict[str, dict[str, int]]] = {}
    for row in property_rows:
        tileset_id = int(row["图块集ID"])
        properties_by_tileset.setdefault(tileset_id, {})[row["图块ID"]] = {
            "passage": int(row["通行标记"]),
            "priority": int(row["优先级"]),
        }
    shape_regions = build_shape_regions()
    output_maps: list[dict[str, object]] = []
    unresolved: list[dict[str, object]] = []
    total_shapes: Counter[tuple[int, int]] = Counter()

    for map_id in MAP_IDS:
        if map_id not in maps_by_id:
            raise ValueError(f"Map {map_id} is missing from 地图概览.csv")
        source = maps_by_id[map_id]
        tileset_id = int(source["图块集ID"])
        if tileset_id not in tilesets_by_id:
            raise ValueError(f"Tileset {tileset_id} for map {map_id} is missing")
        tileset = tilesets_by_id[tileset_id]
        width, height = int(source["宽"]), int(source["高"])
        tileset_name = tileset["图块文件"]
        tileset_path = PROJECT / "assets" / "Graphics" / "Tilesets" / f"{tileset_name}.png"
        tileset_size = png_dimensions(tileset_path)
        autotile_names = json.loads(tileset["自动图块文件JSON"])
        if not isinstance(autotile_names, list):
            raise ValueError(f"Tileset {tileset_id} autotiles are not a list")

        slots: list[dict[str, object]] = []
        for slot in range(AUTOTILE_SLOT_COUNT):
            name = autotile_names[slot] if slot < len(autotile_names) else ""
            asset_path = (
                PROJECT / "assets" / "Graphics" / "Autotiles" / f"{name}.png"
                if name
                else None
            )
            size = png_dimensions(asset_path) if asset_path is not None else None
            frames = size[0] // 96 if size and size[1] == 128 and size[0] % 96 == 0 else 0
            layout_status = "confirmed" if frames else "unconfirmed"
            slot_data: dict[str, object] = {
                "slot": slot,
                "filename": name,
                "asset": f"res://assets/Graphics/Autotiles/{name}.png" if name else "",
                "source_size_px": list(size) if size else None,
                "frame_count": frames,
                "layout_status": layout_status,
            }
            slots.append(slot_data)
            if name and frames == 0:
                unresolved.append({
                    "map_id": map_id,
                    "tileset_id": tileset_id,
                    "slot": slot,
                    "asset": name,
                    "reason": "Missing PNG or dimensions do not match XP 96x128 frame layout.",
                })

        layers = [
            [[0 for _ in range(width)] for _ in range(height)]
            for _ in range(3)
        ]
        map_unresolved: list[dict[str, object]] = []
        shape_usage: Counter[tuple[int, int]] = Counter()
        tile_count = 0
        for tile in tile_rows:
            if int(tile["地图ID"]) != map_id:
                continue
            x, y = int(tile["X"]), int(tile["Y"])
            layer = int(tile["层"])
            tile_id = int(tile["图块ID"])
            if not (0 <= x < width and 0 <= y < height and 0 <= layer < len(layers)):
                issue = {
                    "map_id": map_id,
                    "x": x,
                    "y": y,
                    "layer": layer,
                    "tile_id": tile_id,
                    "reason": "Tile coordinate or layer is outside map bounds.",
                }
                map_unresolved.append(issue)
                unresolved.append(issue)
                continue
            if layers[layer][y][x] != 0:
                issue = {
                    "map_id": map_id,
                    "x": x,
                    "y": y,
                    "layer": layer,
                    "tile_id": tile_id,
                    "reason": "Duplicate exported tile cell; later CSV row takes precedence.",
                }
                map_unresolved.append(issue)
                unresolved.append(issue)
            layers[layer][y][x] = tile_id
            tile_count += int(tile_id != 0)
            if AUTOTILE_BASE_ID <= tile_id < AUTOTILE_BASE_ID + AUTOTILE_SLOT_COUNT * AUTOTILE_SHAPE_COUNT:
                slot, shape = divmod(tile_id - AUTOTILE_BASE_ID, AUTOTILE_SHAPE_COUNT)
                if slot >= len(slots) or not slots[slot]["filename"]:
                    issue = {
                        "map_id": map_id,
                        "x": x,
                        "y": y,
                        "layer": layer,
                        "tile_id": tile_id,
                        "autotile_slot": slot,
                        "shape": shape,
                        "reason": "Tile ID refers to an empty or missing autotile slot.",
                    }
                    map_unresolved.append(issue)
                    unresolved.append(issue)
                shape_usage[(slot, shape)] += 1
                total_shapes[(slot, shape)] += 1
            elif tile_id >= 384:
                local_id = tile_id - 384
                atlas_x = (local_id % 8) * TILE_SIZE
                atlas_y = (local_id // 8) * TILE_SIZE
                if tileset_size is None:
                    issue = {
                        "map_id": map_id,
                        "x": x,
                        "y": y,
                        "layer": layer,
                        "tile_id": tile_id,
                        "reason": f"Missing tileset atlas: {tileset_name}.png",
                    }
                    map_unresolved.append(issue)
                    unresolved.append(issue)
                elif atlas_x + TILE_SIZE > tileset_size[0] or atlas_y + TILE_SIZE > tileset_size[1]:
                    issue = {
                        "map_id": map_id,
                        "x": x,
                        "y": y,
                        "layer": layer,
                        "tile_id": tile_id,
                        "reason": f"Static tileset atlas cell ({atlas_x // TILE_SIZE}, {atlas_y // TILE_SIZE}) exceeds {tileset_size[0]}x{tileset_size[1]} texture.",
                    }
                    map_unresolved.append(issue)
                    unresolved.append(issue)
            elif tile_id != 0:
                issue = {
                    "map_id": map_id,
                    "x": x,
                    "y": y,
                    "layer": layer,
                    "tile_id": tile_id,
                    "reason": "Non-autotile tile ID is outside this converter's supported range.",
                }
                map_unresolved.append(issue)
                unresolved.append(issue)

        output_maps.append({
            "legacy_map_id": map_id,
            "name": source["地图名"],
            "size_cells": [width, height],
            "tile_size_px": TILE_SIZE,
            "tileset_id": tileset_id,
            "tileset_name": tileset["名称"],
            "tileset_asset": f"res://assets/Graphics/Tilesets/{tileset_name}.png",
            "tileset_size_px": list(tileset_size) if tileset_size else None,
            "tileset_tile_size_px": TILE_SIZE,
            "tileset_columns": 8,
            "tileset_static_base_id": 384,
            "autotile_slots": slots,
            "tile_properties": properties_by_tileset.get(tileset_id, {}),
            "layers": layers,
            "statistics": {
                "nonzero_tile_cells": tile_count,
                "distinct_slot_shape_pairs": len(shape_usage),
                "shapes_by_slot": {
                    str(slot): sum(count for (used_slot, _), count in shape_usage.items() if used_slot == slot)
                    for slot in sorted({used_slot for used_slot, _ in shape_usage})
                },
            },
            "unresolved": map_unresolved,
        })

    mapping = {
        "format": "RPG Maker XP autotile",
        "tile_id_formula": "48 + autotile_slot * 48 + shape",
        "autotile_slot_count": AUTOTILE_SLOT_COUNT,
        "shape_count": AUTOTILE_SHAPE_COUNT,
        "tile_size_px": TILE_SIZE,
        "atlas_quadrant_size_px": QUADRANT_SIZE,
        "atlas_grid": [6, 8],
        "quadrant_order": ["top_left", "top_right", "bottom_left", "bottom_right"],
        "shape_regions": shape_regions,
        "reference": "https://github.com/Ancurio/mkxp/blob/master/src/autotiles.cpp",
    }
    demo = {
        "schema_version": 1,
        "source": "Existing RMXP CSV exports; original PNG files are referenced, not modified.",
        "mapping": "res://data/rmxp_xp_autotile_mapping.json",
        "maps": output_maps,
        "unresolved": unresolved,
        "statistics": {
            "map_count": len(output_maps),
            "total_nonzero_tile_cells": sum(
                int(map_data["statistics"]["nonzero_tile_cells"]) for map_data in output_maps
            ),
            "distinct_used_slot_shape_pairs": len(total_shapes),
            "unresolved_count": len(unresolved),
            "used_shapes_by_slot": {
                str(slot): sorted(shape for used_slot, shape in total_shapes if used_slot == slot)
                for slot in sorted({used_slot for used_slot, _ in total_shapes})
            },
        },
    }
    mapping_path = PROJECT / "data" / "rmxp_xp_autotile_mapping.json"
    demo_path = PROJECT / "data" / "rmxp_xp_autotile_demo.json"
    mapping_path.write_text(json.dumps(mapping, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    demo_path.write_text(json.dumps(demo, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"Wrote {mapping_path.relative_to(ROOT)} and {demo_path.relative_to(ROOT)}; "
        f"{len(output_maps)} maps, {len(total_shapes)} used slot/shape pairs, "
        f"{len(unresolved)} unresolved entries."
    )


if __name__ == "__main__":
    main()
