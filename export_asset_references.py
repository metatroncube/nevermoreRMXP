#!/usr/bin/env python3
"""Cross-reference RMXP database/map asset names with files under Graphics/ and Audio/."""
from __future__ import annotations

import csv
import json
import re
from collections import Counter
from pathlib import Path

import export_enemy_catalog as marshal_source


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
GRAPHICS = ROOT / "Graphics"
AUDIO = ROOT / "Audio"
OUT = ROOT / "原项目素材引用映射"

GRAPHIC_DIRS = {
    "Characters": "Graphics/Characters",
    "Battlers": "Graphics/Battlers",
    "Icons": "Graphics/Icons",
    "Animations": "Graphics/Animations",
    "Tilesets": "Graphics/Tilesets",
    "Autotiles": "Graphics/Autotiles",
    "Panoramas": "Graphics/Panoramas",
    "Fogs": "Graphics/Fogs",
    "Battlebacks": "Graphics/Battlebacks",
    "Titles": "Graphics/Titles",
    "Gameovers": "Graphics/Gameovers",
    "Windowskins": "Graphics/Windowskins",
    "Pictures": "Graphics/Pictures",
}

SYSTEM_GRAPHIC_FIELDS = {
    "@battler_name": "Battlers",
    "@battleback_name": "Battlebacks",
    "@title_name": "Titles",
    "@gameover_name": "Gameovers",
    "@windowskin_name": "Windowskins",
}

SYSTEM_AUDIO_FIELDS = {
    "@title_bgm": "BGM", "@battle_bgm": "BGM", "@battle_start_se": "SE",
    "@battle_end_me": "ME", "@gameover_me": "ME", "@actor_collapse_se": "SE",
    "@enemy_collapse_se": "SE", "@battle_transition": "Transitions",
    "@cursor_se": "SE", "@decision_se": "SE", "@cancel_se": "SE",
    "@buzzer_se": "SE", "@equip_se": "SE", "@shop_se": "SE",
    "@save_se": "SE", "@load_se": "SE", "@escape_se": "SE",
}


def value(obj, key, default=None):
    if not isinstance(obj, dict):
        return default
    return marshal_source.val(obj.get(key, default))


def object_rows(data):
    if isinstance(data, list):
        return [(index, obj) for index, obj in enumerate(data) if isinstance(obj, dict)]
    if isinstance(data, dict) and isinstance(data.get("__hash__"), list):
        return [(key, obj) for key, obj in data["__hash__"] if isinstance(obj, dict)]
    if isinstance(data, dict):
        return [(value(data, "@id", 1), data)]
    return []


def media_index(root: Path, category: str):
    media_root = root / category
    found = {}
    if not media_root.exists():
        return found
    for path in media_root.rglob("*"):
        if path.is_file():
            found.setdefault(path.stem.casefold(), []).append(path)
    for paths in found.values():
        paths.sort(key=lambda path: path.as_posix().casefold())
    return found


def whole_tree_index(root: Path):
    found = {}
    if not root.exists():
        return found
    for path in root.rglob("*"):
        if path.is_file():
            found.setdefault(path.stem.casefold(), []).append(path)
    for paths in found.values():
        paths.sort(key=lambda path: path.as_posix().casefold())
    return found


def write_csv(path: Path, fields: list[str], rows: list[dict]) -> None:
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    OUT.mkdir(exist_ok=True)
    refs: list[dict] = []
    map_tileset_refs: list[dict] = []
    animation_links: list[dict] = []
    enemy_sprite_rows: list[dict] = []
    indexes = {category: media_index(ROOT, rel_path) for category, rel_path in GRAPHIC_DIRS.items()}
    audio_indexes = {folder: media_index(AUDIO, folder) for folder in ("BGM", "BGS", "SE", "ME")}
    audio_indexes["Transitions"] = media_index(GRAPHICS, "Transitions")
    other_graphics_index = whole_tree_index(GRAPHICS)
    other_audio_index = whole_tree_index(AUDIO)

    def add_ref(owner_type: str, owner_id, owner_name: str, source_file: str, source_context: str,
                field: str, category: str, declared_name, extra: str = "") -> dict:
        name = str(declared_name or "").strip()
        index = audio_indexes.get(category) if category in audio_indexes else indexes.get(category, {})
        if not name:
            status, matched, other_matches = "empty", [], []
        else:
            stem = Path(name.replace("\\", "/")).stem.casefold()
            matched = index.get(stem, [])
            if matched:
                status = "ambiguous" if len(matched) > 1 else "matched"
                other_matches = []
            else:
                whole_index = other_audio_index if category in ("BGM", "BGS", "SE", "ME") else other_graphics_index
                other_matches = whole_index.get(stem, [])
                status = "other_folder" if other_matches else "missing"
        is_audio = category in ("BGM", "BGS", "SE", "ME", "Transitions")
        base = AUDIO if is_audio and category != "Transitions" else GRAPHICS
        paths = [path.relative_to(base).as_posix() for path in matched]
        record = {
            "对象类型": owner_type, "对象ID": owner_id, "对象名称": owner_name,
            "来源文件": source_file, "来源上下文": source_context,
            "字段": field, "素材目录": category, "数据库素材名": name,
            "匹配状态": status,
            "素材相对路径": " | ".join(
                ("Audio/" if is_audio and category != "Transitions" else "Graphics/") + path
                for path in paths
            ),
            "其他目录候选路径": " | ".join(path.relative_to(ROOT).as_posix() for path in other_matches),
            "附加信息": extra,
        }
        refs.append(record)
        return record

    def add_database_assets(filename: str, owner_type: str, field_categories: dict[str, str]) -> list[tuple[int, dict]]:
        data = marshal_source.load_rx(DATA / filename)
        objects = object_rows(data)
        result = []
        for slot, obj in objects:
            object_id = value(obj, "@id", slot)
            name = str(value(obj, "@name", "") or "")
            result.append((object_id, obj))
            for field, category in field_categories.items():
                add_ref(owner_type, object_id, name, filename, "", field, category, value(obj, field, ""))
        return result

    actors = add_database_assets("Actors.rxdata", "Actor", {"@character_name": "Characters", "@battler_name": "Battlers"})
    enemies = add_database_assets("Enemies.rxdata", "Enemy", {"@battler_name": "Battlers"})
    for filename, owner_type in (("Items.rxdata", "Item"), ("Weapons.rxdata", "Weapon"),
                                 ("Armors.rxdata", "Armor"), ("Skills.rxdata", "Skill")):
        add_database_assets(filename, owner_type, {"@icon_name": "Icons"})

    animations_data = marshal_source.load_rx(DATA / "Animations.rxdata")
    animations = {}
    for slot, animation in object_rows(animations_data):
        animation_id = value(animation, "@id", slot)
        animations[animation_id] = animation
        add_ref("Animation", animation_id, str(value(animation, "@name", "") or ""),
                "Animations.rxdata", "", "@animation_name", "Animations", value(animation, "@animation_name", ""))

    # Link the animation IDs used by database objects to their animation sheets.
    animation_sources = [
        ("Enemies.rxdata", "Enemy", "@animation1_id"), ("Enemies.rxdata", "Enemy", "@animation2_id"),
        ("Items.rxdata", "Item", "@animation1_id"), ("Items.rxdata", "Item", "@animation2_id"),
        ("Weapons.rxdata", "Weapon", "@animation1_id"), ("Weapons.rxdata", "Weapon", "@animation2_id"),
        ("Skills.rxdata", "Skill", "@animation1_id"), ("Skills.rxdata", "Skill", "@animation2_id"),
        ("States.rxdata", "State", "@animation_id"),
    ]
    for filename, owner_type, field in animation_sources:
        for slot, obj in object_rows(marshal_source.load_rx(DATA / filename)):
            animation_id = value(obj, field, 0)
            if not isinstance(animation_id, int) or animation_id <= 0:
                continue
            animation = animations.get(animation_id, {})
            animation_name = str(value(animation, "@name", "") or "")
            graphic_name = str(value(animation, "@animation_name", "") or "")
            linked_ref = next((r for r in reversed(refs) if r["对象类型"] == "Animation" and
                               r["对象ID"] == animation_id and r["字段"] == "@animation_name"), None)
            animation_links.append({
                "引用对象类型": owner_type, "引用对象ID": value(obj, "@id", slot),
                "引用对象名称": str(value(obj, "@name", "") or ""), "引用字段": field,
                "动画ID": animation_id, "动画名称": animation_name,
                "动画素材名": graphic_name,
                "动画素材路径": linked_ref["素材相对路径"] if linked_ref else "",
                "动画资源状态": "动画ID不存在" if not animation else (linked_ref["匹配状态"] if linked_ref else "无动画图片名"),
            })

    tilesets_data = marshal_source.load_rx(DATA / "Tilesets.rxdata")
    tilesets = {}
    for slot, tileset in object_rows(tilesets_data):
        tileset_id = value(tileset, "@id", slot)
        tileset_name = str(value(tileset, "@name", "") or "")
        tilesets[tileset_id] = tileset
        for field, category in (("@tileset_name", "Tilesets"), ("@panorama_name", "Panoramas"),
                                ("@fog_name", "Fogs"), ("@battleback_name", "Battlebacks")):
            add_ref("Tileset", tileset_id, tileset_name, "Tilesets.rxdata", "", field, category, value(tileset, field, ""))
        autotiles = value(tileset, "@autotile_names", []) or []
        for autotile_slot, autotile_name in enumerate(autotiles):
            add_ref("Tileset Autotile", tileset_id, tileset_name, "Tilesets.rxdata",
                    f"autotile slot {autotile_slot}", "@autotile_names", "Autotiles", autotile_name,
                    extra=f"autotile_slot={autotile_slot}")

    map_info_data = marshal_source.load_rx(DATA / "MapInfos.rxdata")
    map_infos = {map_id: info for map_id, info in object_rows(map_info_data)}
    enemy_data = marshal_source.load_rx(DATA / "Enemies.rxdata")
    enemies = {value(obj, "@id", slot): obj for slot, obj in object_rows(enemy_data)}
    enemy_appearance_counts = Counter()
    for map_path in sorted(DATA.glob("Map[0-9][0-9][0-9].rxdata")):
        map_id = int(map_path.stem[3:])
        map_obj = marshal_source.load_rx(map_path)
        info = map_infos.get(map_id, {})
        map_name = str(value(info, "@name", "") or "")
        tileset_id = value(map_obj, "@tileset_id", 0)
        tileset = tilesets.get(tileset_id, {})
        tileset_name = str(value(tileset, "@name", "") or "")
        base_name = value(tileset, "@tileset_name", "")
        map_tileset_refs.append({
            "地图ID": map_id, "地图名": map_name, "图块集ID": tileset_id,
            "图块集名称": tileset_name, "Tileset素材名": base_name,
            "Tileset素材路径": next((r["素材相对路径"] for r in reversed(refs)
                                     if r["对象类型"] == "Tileset" and r["对象ID"] == tileset_id and r["字段"] == "@tileset_name"), ""),
            "Autotile素材名JSON": json.dumps(value(tileset, "@autotile_names", []) or [], ensure_ascii=False),
            "说明": "可与地图图块导出中的图块ID、坐标和层字段连接；此表关联素材文件，不解码图块ID到图集子矩形。",
        })

        events = map_obj.get("@events", {}) if isinstance(map_obj, dict) else {}
        event_pairs = events.get("__hash__", []) if isinstance(events, dict) else []
        for event_id, event in event_pairs:
            event_name = str(value(event, "@name", "") or "")
            enemy_match = re.match(r"^怪物\s*(\d+)", event_name)
            enemy_id = int(enemy_match.group(1)) if enemy_match else None
            enemy = enemies.get(enemy_id, {}) if enemy_id is not None else {}
            enemy_name = str(value(enemy, "@name", "") or "").split(":", 1)[0]
            for page_index, page in enumerate(event.get("@pages", []) or [], 1):
                graphic = page.get("@graphic", {}) if isinstance(page, dict) else {}
                char_name = value(graphic, "@character_name", "")
                if char_name:
                    add_ref("Map Event Character", event_id, event_name, map_path.name,
                            f"map={map_id}; page={page_index}", "@character_name", "Characters", char_name)
                if enemy_match and char_name:
                    battler_name = str(value(enemy, "@battler_name", "") or "")
                    direction = value(graphic, "@direction", "")
                    pattern = value(graphic, "@pattern", "")
                    sprite_path = ""
                    sprite_status = "missing"
                    sprite_matches = indexes["Characters"].get(Path(str(char_name)).stem.casefold(), [])
                    if len(sprite_matches) == 1:
                        sprite_path = sprite_matches[0].relative_to(GRAPHICS).as_posix()
                        sprite_status = "matched"
                    elif len(sprite_matches) > 1:
                        sprite_path = " | ".join(p.relative_to(GRAPHICS).as_posix() for p in sprite_matches)
                        sprite_status = "ambiguous"
                    elif other_graphics_index.get(Path(str(char_name)).stem.casefold()):
                        sprite_path = " | ".join(p.relative_to(GRAPHICS).as_posix() for p in other_graphics_index[Path(str(char_name)).stem.casefold()])
                        sprite_status = "other_folder"
                    row_index = (int(direction) // 2 - 1) if isinstance(direction, int) and direction in (2, 4, 6, 8) else ""
                    frame_index = int(pattern) if isinstance(pattern, int) and 0 <= pattern <= 3 else ""
                    enemy_sprite_rows.append({
                        "敌人ID": enemy_id, "敌人名": enemy_name, "敌人数据库战斗图字段": battler_name,
                        "地图ID": map_id, "地图名": map_name, "事件ID": event_id, "事件名": event_name,
                        "事件页": page_index, "角色素材名": char_name, "角色素材路径": sprite_path,
                        "角色素材匹配状态": sprite_status, "色相": value(graphic, "@character_hue", ""),
                        "事件方向": direction, "精灵表形象行": row_index, "动画帧列": frame_index,
                        "精灵表列数": 4, "精灵表行数": 4,
                        "映射来源": "事件名 怪物<ID> + ★EnemyReady.rb 的 new_enemy() / $fleicon",
                    })
                    if sprite_status == "matched":
                        enemy_appearance_counts[enemy_id] += 1

        for bgm_key, category in (("@bgm", "BGM"), ("@bgs", "BGS")):
            audio = map_obj.get(bgm_key, {}) if isinstance(map_obj, dict) else {}
            audio_name = value(audio, "@name", "")
            if audio_name:
                add_ref("Map Audio", map_id, map_name, map_path.name, "", bgm_key, category, audio_name,
                        extra=f"volume={value(audio, '@volume', '')}; pitch={value(audio, '@pitch', '')}")

    system = marshal_source.load_rx(DATA / "System.rxdata")
    for field, category in SYSTEM_GRAPHIC_FIELDS.items():
        add_ref("System", 1, "System", "System.rxdata", "", field, category, value(system, field, ""))
    for field, category in SYSTEM_AUDIO_FIELDS.items():
        audio = system.get(field, {}) if isinstance(system, dict) else {}
        audio_name = value(audio, "@name", "")
        if audio_name:
            add_ref("System Audio", 1, "System", "System.rxdata", "", field, category, audio_name,
                    extra=f"volume={value(audio, '@volume', '')}; pitch={value(audio, '@pitch', '')}")

    # Inventory files so unmatched references can be checked against the actual archive.
    inventory = []
    for base in (GRAPHICS, AUDIO):
        if not base.exists():
            continue
        for path in sorted((p for p in base.rglob("*") if p.is_file()), key=lambda p: p.as_posix().casefold()):
            inventory.append({"素材相对路径": path.relative_to(ROOT).as_posix(),
                              "扩展名": path.suffix, "文件大小": path.stat().st_size})

    status_counts = Counter(row["匹配状态"] for row in refs)
    category_counts = Counter((row["素材目录"], row["匹配状态"]) for row in refs)
    summary = [{"素材目录": folder, "匹配状态": status, "引用记录数": count}
               for (folder, status), count in sorted(category_counts.items())]

    write_csv(OUT / "对象素材引用.csv", ["对象类型", "对象ID", "对象名称", "来源文件", "来源上下文",
                                        "字段", "素材目录", "数据库素材名", "匹配状态", "素材相对路径",
                                        "其他目录候选路径", "附加信息"], refs)
    write_csv(OUT / "地图图块集素材关联.csv", ["地图ID", "地图名", "图块集ID", "图块集名称", "Tileset素材名",
                                             "Tileset素材路径", "Autotile素材名JSON", "说明"], map_tileset_refs)
    write_csv(OUT / "动画ID素材关联.csv", ["引用对象类型", "引用对象ID", "引用对象名称", "引用字段", "动画ID",
                                          "动画名称", "动画素材名", "动画素材路径", "动画资源状态"], animation_links)
    write_csv(OUT / "敌人地图角色形象映射.csv", ["敌人ID", "敌人名", "敌人数据库战斗图字段", "地图ID", "地图名",
                                              "事件ID", "事件名", "事件页", "角色素材名", "角色素材路径",
                                              "角色素材匹配状态", "色相", "事件方向", "精灵表形象行", "动画帧列",
                                              "精灵表列数", "精灵表行数", "映射来源"], enemy_sprite_rows)
    write_csv(OUT / "素材引用汇总.csv", ["素材目录", "匹配状态", "引用记录数"], summary)
    write_csv(OUT / "Graphics与Audio文件清单.csv", ["素材相对路径", "扩展名", "文件大小"], inventory)

    overview = {
        "reference_rows": len(refs), "status_counts": dict(status_counts),
        "graphics_audio_file_count": len(inventory), "map_tileset_links": len(map_tileset_refs),
        "animation_id_links": len(animation_links),
        "enemy_map_sprite_rows": len(enemy_sprite_rows),
        "enemy_ids_with_map_sprite_matches": len(enemy_appearance_counts),
        "enemy_ids_with_empty_battler_and_map_sprite": len({enemy_id for enemy_id, enemy in enemies.items()
                                                             if not value(enemy, "@battler_name", "")}
                                                            & set(enemy_appearance_counts)),
        "missing_rows": sum(1 for row in refs if row["匹配状态"] == "missing"),
        "ambiguous_rows": sum(1 for row in refs if row["匹配状态"] == "ambiguous"),
        "empty_rows": sum(1 for row in refs if row["匹配状态"] == "empty"),
        "notes": [
            "匹配按数据库素材名与 Graphics/Audio 文件基名进行，不读取或识别图片内容。",
            "图块表关联到地图使用的 Tileset 与 Autotile 文件；Tile ID 到图集具体子矩形未在此脚本解码。",
            "事件脚本中的动态资源路径不在本次静态字段映射范围内。",
            "Enemy 的 @battler_name 为空只代表未指定标准战斗图；地图事件 character sheet 关联见敌人地图角色形象映射.csv。",
        ],
    }
    (OUT / "素材引用统计.json").write_text(json.dumps(overview, ensure_ascii=False, indent=2), encoding="utf-8")
    (OUT / "导出说明.md").write_text(
        "# 原项目对象到素材文件的引用映射\n\n"
        "由根目录 `export_asset_references.py` 只读扫描 `Data/*.rxdata` 与 `Graphics/`、`Audio/` 文件名生成。仅检查数据库/地图中声明的资源名是否能在对应素材目录按文件基名找到文件；不做图片识别、不改源素材、不向 Godot 项目导出文件。\n\n"
        "- `对象素材引用.csv`：Actor/Enemy/物品/武器/防具/技能图标、动画图片、Tileset/Autotile、System、地图事件角色和地图 BGM/BGS 的来源字段与目标路径。\n"
        "- `地图图块集素材关联.csv`：每张地图使用的图块集及其 Tileset/Autotile 文件，可按地图 ID 与既有 `地图数据导出/地图图块.csv` 连接。Tile ID 到图集具体子矩形尚未解码。\n"
        "- `动画ID素材关联.csv`：数据库对象引用的动画 ID 到动画数据库记录及其 Graphics/Animations 图片。\n"
        "- `敌人地图角色形象映射.csv`：用地图事件名 `怪物<ID>` 关联敌人数据库 ID，并记录事件页的角色素材、方向/形象行和帧列。项目 `★EnemyReady.rb` 会在 Enemy 的 `battler_name` 为空且有事件 ID 时，将地图事件 character 信息写入 `$fleicon`；`●Window_EnemyDate.rb` 按 direction 选择行（direction / 2 - 1）、pattern 选择帧。这里的方向/帧来自静态事件页配置；若运行时移动路线改变事件朝向，则最终显示行可能变化。同一地图层若同一敌人 ID 有多个不同事件素材，运行时 `$floorenemies.include?` 逻辑只保留首次注册的那一个，因此本表是逐事件候选映射。\n"
        "- `素材引用汇总.csv`、`素材引用统计.json`：匹配、缺失、空字段及歧义数量。\n"
        "- `Graphics与Audio文件清单.csv`：源素材文件相对路径、扩展名和大小，用于人工核查。\n\n"
        "`matched` 表示目标目录找到唯一同名文件；`other_folder` 表示目标目录没找到，但 Graphics/Audio 其他目录存在同名文件（候选位置单列）；`missing` 表示整个对应根目录也没找到同名文件；`ambiguous` 表示同一基名存在多个文件；`empty` 表示该数据库字段为空。Enemy 的 `@battler_name` 为空并不等于没有敌人形象；地图角色图像由 `敌人地图角色形象映射.csv` 单独关联。脚本中的动态拼接路径、事件运行时生成图片名等需单独分析。\n",
        encoding="utf-8",
    )
    print(json.dumps({
        "references": len(refs), "statuses": dict(status_counts),
        "graphics_audio_files": len(inventory), "map_tileset_links": len(map_tileset_refs),
        "animation_id_links": len(animation_links), "output": str(OUT),
    }, ensure_ascii=False))


if __name__ == "__main__":
    main()
