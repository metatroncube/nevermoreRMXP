#!/usr/bin/env python3
"""Classify empty asset-reference fields without inspecting or exporting image data."""
from __future__ import annotations

import csv
import json
from collections import Counter
from pathlib import Path

import export_enemy_catalog as marshal_source


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
GRAPHICS = ROOT / "Graphics"
OUT = ROOT / "原项目素材引用映射"


def rows(path: Path):
    with path.open("r", newline="", encoding="utf-8-sig") as stream:
        return list(csv.DictReader(stream))


def write_csv(path: Path, fields, items):
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(items)


def db_rows(filename: str):
    data = marshal_source.load_rx(DATA / filename)
    if not isinstance(data, list):
        return []
    return [(index, obj) for index, obj in enumerate(data) if isinstance(obj, dict)]


def media_by_stem(folder: str):
    media_root = GRAPHICS / folder
    result = {}
    if media_root.exists():
        for path in media_root.rglob("*"):
            if path.is_file():
                result.setdefault(path.stem.casefold(), []).append(path.relative_to(ROOT).as_posix())
    return result


def value(obj, key, default=None):
    if not isinstance(obj, dict):
        return default
    return marshal_source.val(obj.get(key, default))


def main():
    empty_refs = [row for row in rows(OUT / "对象素材引用.csv") if row["匹配状态"] == "empty"]
    enemy_sprite_rows = rows(OUT / "敌人地图角色形象映射.csv")
    enemy_sprites = {}
    for row in enemy_sprite_rows:
        if row["角色素材匹配状态"] == "matched":
            enemy_sprites.setdefault(row["敌人ID"], set()).add(row["角色素材路径"])

    battlers = media_by_stem("Battlers")
    icons = media_by_stem("Icons")
    tilesets = {value(obj, "@id", slot): obj for slot, obj in db_rows("Tilesets.rxdata")}
    animations = {value(obj, "@id", slot): obj for slot, obj in db_rows("Animations.rxdata")}

    classified = []
    for row in empty_refs:
        object_type = row["对象类型"]
        owner_id = row["对象ID"]
        owner_name = row["对象名称"].strip()
        field = row["字段"]
        context = row["来源上下文"]
        category = "需进一步追查"
        confidence = "待查"
        candidate_paths = ""
        rationale = "尚无确定的静态映射规则。"

        if object_type == "Enemy":
            if not owner_name:
                category, confidence = "空数据库槽位", "高"
                rationale = "敌人记录名称为空，是未配置的数组槽位。"
            elif owner_id in enemy_sprites:
                category, confidence = "已由地图角色表关联", "高"
                candidate_paths = " | ".join(sorted(enemy_sprites[owner_id]))
                rationale = "battler_name 为空；地图事件名 怪物<ID> 和 EnemyReady 的运行时回退逻辑提供了角色表素材。"
            elif str(owner_id) == "144":
                category, confidence = "运行时使用Actor战斗图", "高"
                candidate_paths = "按当前 Actor.name 动态查找 Graphics/Battlers；具体路径随当前角色变化"
                rationale = "★EnemyReady.rb 对玩家镜像敌人 144 会把 battler_name 设为当前 Actor.name，故该敌人不是固定角色图字段。"
            else:
                category, confidence = "动态/特殊敌人待查", "待查"
                rationale = "有敌人名称，但当前地图事件命名扫描没有关联到角色表；可能由脚本生成、属于特殊记录或未使用。"
        elif object_type == "Actor":
            if not owner_name:
                category, confidence = "空数据库槽位", "高"
                rationale = "Actor 记录名称为空，是未配置的数组槽位。"
            elif field == "@battler_name":
                matches = battlers.get(owner_name.casefold(), [])
                if matches:
                    category, confidence = "按Actor名称找到战斗图候选", "中"
                    candidate_paths = " | ".join(matches)
                    rationale = "字段为空，但 Battlers 中有同名文件；是否由自定义战斗逻辑使用仍需核对。"
                else:
                    category, confidence = "角色战斗图来源待查", "待查"
                    rationale = "Actor 的地图 character_name 单独映射；该 battler_name 字段为空，尚未确认角色战斗表现使用何种资源。"
            else:
                category, confidence = "空角色数据库槽位", "高"
                rationale = "Actor 名称为空且 character_name 为空，是未配置的数组槽位。"
        elif object_type in ("Item", "Weapon", "Armor", "Skill"):
            if not owner_name:
                category, confidence = "空数据库槽位", "高"
                rationale = "记录名称为空，是未配置的数据库数组槽位。"
            else:
                names = [owner_name, owner_name + "物品"]
                possible = []
                for candidate in names:
                    possible.extend(icons.get(candidate.casefold(), []))
                if possible:
                    category, confidence = "名称图标候选待核实", "低"
                    candidate_paths = " | ".join(sorted(set(possible)))
                    rationale = "对象名或项目物品图标后缀与 Icons 文件同名；icon_name 为空，尚未证实运行时回退会使用该文件。"
                else:
                    category, confidence = "有名对象未指定图标", "中"
                    rationale = "没有标准 icon_name，也没有同名图标候选；可能是无图标对象、特殊 UI 表示或字段未配置。"
        elif object_type == "Tileset Autotile":
            tileset = tilesets.get(int(owner_id), {}) if str(owner_id).isdigit() else {}
            if not value(tileset, "@name", ""):
                category, confidence = "空图块集槽位", "高"
                rationale = "所属 Tileset 未命名；该 Autotile 空项属于空图块集槽位。"
            else:
                category, confidence = "未使用的可选Autotile槽", "高"
                rationale = "Tileset 有名称但此自动元件槽为空；RMXP 图块集允许只配置部分 Autotile。"
        elif object_type == "Tileset":
            if not owner_name:
                category, confidence = "空图块集槽位", "高"
                rationale = "Tileset 未命名，关联字段属于空数据库槽位。"
            elif field in ("@panorama_name", "@fog_name", "@battleback_name"):
                category, confidence = "可选背景未指定", "高"
                rationale = "该命名 Tileset 没有设置此可选背景层，不代表素材文件丢失。"
            else:
                category, confidence = "图块集素材字段待查", "待查"
                rationale = "Tileset 有名称但 tileset_name 为空，需要核对是否由脚本或其他地图设置替代。"
        elif object_type == "Animation":
            if not owner_name:
                category, confidence = "空动画数据库槽位", "高"
                rationale = "动画名称为空，是未配置的数组槽位。"
            else:
                animation = animations.get(int(owner_id), {}) if str(owner_id).isdigit() else {}
                frames = animation.get("@frames", []) or []
                all_cells_empty = all(int(value(frame, "@cell_max", 0) or 0) == 0 for frame in frames)
                if all_cells_empty:
                    category, confidence = "无外部精灵单元的空动画", "中"
                    rationale = "动画虽有名称，但图片字段为空且每帧 cell_max 都为 0；需检查事件/脚本是否将它作为占位或自定义效果标记。"
                else:
                    category, confidence = "动画图像来源待查", "待查"
                    rationale = "动画帧包含单元但 animation_name 为空，可能由脚本提供图像或数据不完整。"
        elif object_type == "System":
            category, confidence = "系统图像字段为空待核", "待查"
            rationale = "System 字段留空；需结合启动/战斗脚本确认是否使用默认背景、纯色或运行时绘制。"

        classified.append({
            "对象类型": object_type, "对象ID": owner_id, "对象名称": row["对象名称"],
            "来源文件": row["来源文件"], "来源上下文": context, "字段": field,
            "素材目录": row["素材目录"], "分类": category, "置信度": confidence,
            "候选素材路径": candidate_paths, "判定说明": rationale,
        })

    counts = Counter(item["分类"] for item in classified)
    write_csv(OUT / "空素材字段判定.csv", ["对象类型", "对象ID", "对象名称", "来源文件", "来源上下文",
                                          "字段", "素材目录", "分类", "置信度", "候选素材路径", "判定说明"], classified)
    summary = {
        "empty_field_rows": len(classified),
        "classification_counts": dict(counts),
        "notes": [
            "此表将空数据库槽位和可选未配置字段与真正待查的对象分开。",
            "Enemy 地图角色表映射依赖怪物<ID>命名事件；未命中的敌人不能据此判定没有素材。",
            "不读取图片像素、不修改 Graphics/Audio、不向 ProjectNeverMore/assets 写入素材。",
        ],
    }
    (OUT / "空素材字段判定统计.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    (OUT / "空素材字段处理说明.md").write_text(
        "# 空素材字段判定\n\n"
        "这是对 `对象素材引用.csv` 中空字段的分类，不把空字符串一概视为缺失素材。\n\n"
        "- `空数据库槽位` / `空图块集槽位` / `空动画数据库槽位`：记录本身没有名称，通常是数据库数组中的空槽。\n"
        "- `可选背景未指定` / `未使用的可选Autotile槽`：命名图块集未配置相应可选层。\n"
        "- `已由地图角色表关联`：敌人标准 battler_name 为空，但地图事件提供了角色表素材；详见 `敌人地图角色形象映射.csv`。\n"
        "- `待查`：仍需检查动态脚本、事件引用或自定义界面，不能当成已确认缺图。\n\n"
        "证据强度写在 `置信度` 列。名称匹配候选不是运行时调用的证明；应在迁移时保留候选并继续核对脚本。\n",
        encoding="utf-8",
    )
    print(json.dumps({"empty_rows": len(classified), "classifications": dict(counts), "out": str(OUT)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
