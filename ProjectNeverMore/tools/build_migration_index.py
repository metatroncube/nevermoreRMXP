#!/usr/bin/env python3
"""Create a Godot-readable catalog for the existing RMXP export datasets."""

from __future__ import annotations

import csv
import json
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
OUT_JSON = PROJECT / "data" / "migration_index.json"
OUT_MD = PROJECT / "reports" / "migration_data_catalog.md"


def read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def to_int(value: Any, default: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def csv_metadata(path: Path) -> tuple[int, list[str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        fields = list(reader.fieldnames or [])
        count = sum(1 for _ in reader)
    return count, fields


# id_field uses original RMXP identifiers. Composite keys are listed in order.
CSV_DATASETS: list[dict[str, Any]] = [
    {
        "dataset_id": "maps.overview", "domain": "map",
        "source_file": "地图数据导出/地图概览.csv", "primary_key": ["地图ID"],
        "foreign_keys": [{"fields": ["父地图ID"], "target": "maps.overview.地图ID"},
                         {"fields": ["图块集ID"], "target": "maps.tilesets.图块集ID"}],
        "description": "地图索引、父子层级、尺寸、Tileset、音乐及导出计数。",
        "conversion": "地图ID和图块集ID作为整数保留；JSON列仍是原始JSON文本，消费时单独解析。",
        "limitations": ["父地图关系不等于实际传送关系；实际转场见 maps.event_commands 或 relations.edges。"],
    },
    {
        "dataset_id": "maps.events", "domain": "event",
        "source_file": "地图数据导出/地图事件.csv", "primary_key": ["地图ID", "事件ID"],
        "foreign_keys": [{"fields": ["地图ID"], "target": "maps.overview.地图ID"}],
        "description": "地图事件名称与坐标。",
        "conversion": "使用复合键(地图ID,事件ID)；事件名中的怪物编号仅作为关联线索，不代替事件ID。",
        "limitations": ["命名规则不覆盖事件脚本生成或运行时创建的对象。"],
    },
    {
        "dataset_id": "maps.event_pages", "domain": "event",
        "source_file": "地图数据导出/地图事件页面.csv", "primary_key": ["地图ID", "事件ID", "页面"],
        "foreign_keys": [{"fields": ["地图ID", "事件ID"], "target": "maps.events"}],
        "description": "事件页触发方式、出现条件、图像与移动设置。",
        "conversion": "页面号按原始1-based编号保留；出现条件字段应按RMXP语义解释。",
        "limitations": ["静态页面条件数据不代表某时刻运行时最终激活的页。"],
    },
    {
        "dataset_id": "maps.event_commands", "domain": "event",
        "source_file": "地图数据导出/地图事件指令.csv",
        "primary_key": ["地图ID", "事件ID", "页面", "指令序号"],
        "foreign_keys": [{"fields": ["地图ID", "事件ID", "页面"], "target": "maps.event_pages"}],
        "description": "地图事件有序指令流，保留参数JSON、原始脚本/注释/文字。",
        "conversion": "复合键包含原始指令序号；参数JSON在导入层解析为Variant，字符串原文原样保留。",
        "limitations": ["355/655脚本字符串是审计数据；不应eval为Ruby。"],
    },
    {
        "dataset_id": "maps.tile_layers", "domain": "map",
        "source_file": "地图数据导出/地图图块.csv",
        "primary_key": ["地图ID", "X", "Y", "层"],
        "foreign_keys": [{"fields": ["地图ID"], "target": "maps.overview.地图ID"},
                         {"fields": ["图块集ID"], "target": "maps.tilesets.图块集ID"}],
        "description": "非零地图图块单元，保留坐标、图层和原始Tile ID。",
        "conversion": "坐标与层按整数使用；Tile ID 48–383可按自动图块公式解码，>=384为普通Tileset区间。",
        "limitations": ["该导出只列非零单元；未列位置代表空图块。"],
    },
    {
        "dataset_id": "maps.tilesets", "domain": "map",
        "source_file": "地图数据导出/图块集.csv", "primary_key": ["图块集ID"],
        "foreign_keys": [],
        "description": "Tileset、Autotile、战斗背景等素材字段。",
        "conversion": "将素材名映射到 Graphics 子目录；自动图块列表JSON解析为有序数组，槽位顺序不可重排。",
        "limitations": ["字段为空表示未指定；不自动推断替代素材。"],
    },
    {
        "dataset_id": "maps.tileset_properties", "domain": "map",
        "source_file": "地图数据导出/图块属性.csv", "primary_key": ["图块集ID", "图块ID"],
        "foreign_keys": [{"fields": ["图块集ID"], "target": "maps.tilesets.图块集ID"}],
        "description": "地形标记、优先级及方向通行位。",
        "conversion": "通行标记按位标志处理；不可简化成单一可走/不可走值。",
        "limitations": ["运行时通行还需结合图层、优先级、角色状态和事件碰撞规则。"],
    },
    {
        "dataset_id": "enemies.catalog", "domain": "enemy",
        "source_file": "敌人数据导出/敌人基础属性.csv", "primary_key": ["怪物ID"],
        "foreign_keys": [],
        "description": "敌人基础属性及导出时可识别的Load后属性。",
        "conversion": "怪物ID作为原始整数键；基础值与Load后覆盖值分字段保留，不合并覆盖来源。",
        "limitations": ["无法静态确定的脚本运行时更改见 enemies.script_overrides；不要只依赖基础值。"],
    },
    {
        "dataset_id": "enemies.map_placements", "domain": "enemy",
        "source_file": "敌人数据导出/地图敌人位置.csv",
        "primary_key": ["地图ID", "事件ID", "怪物ID"],
        "foreign_keys": [{"fields": ["地图ID", "事件ID"], "target": "maps.events"},
                         {"fields": ["怪物ID"], "target": "enemies.catalog.怪物ID"}],
        "description": "由地图事件命名/事件数据关联出的敌人放置位置。",
        "conversion": "优先用地图ID+事件ID定位实例，再用怪物ID读取敌人模板。",
        "limitations": ["同一敌人ID可在多个事件出现；空战斗图字段不表示没有地图精灵。"],
    },
    {
        "dataset_id": "enemies.skill_parameters", "domain": "enemy",
        "source_file": "敌人数据导出/敌人技能与参数.csv",
        "primary_key": ["怪物ID", "技能ID", "怪物名参数序号"],
        "foreign_keys": [{"fields": ["怪物ID"], "target": "enemies.catalog.怪物ID"}],
        "description": "敌人技能使用和字符串参数的导出结果。",
        "conversion": "保留原始参数字符串和提取状态；仅对有明确语法的参数做类型转换。",
        "limitations": ["不保证覆盖所有由Ruby脚本动态组装的技能。"],
    },
    {
        "dataset_id": "enemies.skill_references", "domain": "enemy",
        "source_file": "敌人数据导出/技能被敌人引用.csv",
        "primary_key": ["怪物ID", "技能ID", "技能顺序"],
        "foreign_keys": [{"fields": ["怪物ID"], "target": "enemies.catalog.怪物ID"}],
        "description": "技能到敌人的反向引用。",
        "conversion": "用怪物ID和技能ID连接；原始顺序作为战斗行为审计数据。",
        "limitations": ["引用关系本身不等于技能效果实现。"],
    },
    {
        "dataset_id": "enemies.script_overrides", "domain": "enemy",
        "source_file": "敌人数据导出/怪物属性脚本覆盖.csv",
        "primary_key": ["怪物ID", "脚本", "方法", "行号"],
        "foreign_keys": [{"fields": ["怪物ID"], "target": "enemies.catalog.怪物ID"}],
        "description": "已识别的脚本内固定怪物属性覆盖。",
        "conversion": "保留来源脚本、方法、行号、覆盖字段和原始代码行；转换后的值不覆盖证据字段。",
        "limitations": ["只记录静态识别到的覆盖；动态计算结果可能无法还原。"],
    },
    {
        "dataset_id": "enemies.script_name_candidates", "domain": "enemy",
        "source_file": "敌人数据导出/脚本内敌人名称与参数.csv",
        "primary_key": ["怪物ID", "脚本", "行号"],
        "foreign_keys": [],
        "description": "脚本中通过名称/文本出现的敌人与参数线索。",
        "conversion": "作为待人工核验的候选记录，不自动合并到敌人模板。",
        "limitations": ["名称相同不保证数据库ID相同。"],
    },
    {
        "dataset_id": "enemies.explicit_overrides", "domain": "enemy",
        "source_file": "敌人数据导出/脚本显式怪物覆盖.csv",
        "primary_key": ["脚本", "行号", "怪物ID", "字段"],
        "foreign_keys": [{"fields": ["怪物ID"], "target": "enemies.catalog.怪物ID"}],
        "description": "脚本中显式指定怪物ID的覆盖记录。",
        "conversion": "保持与基础属性表分离，并按来源位置关联。",
        "limitations": ["是否实际执行仍取决于运行分支和调用时机。"],
    },
]


def add_csv_dataset(definition: dict[str, Any]) -> dict[str, Any]:
    source_file = str(definition["source_file"])
    path = ROOT / source_file
    if not path.is_file():
        raise FileNotFoundError(path)
    count, fields = csv_metadata(path)
    missing_key_fields = sorted(set(definition.get("primary_key", [])) - set(fields))
    if missing_key_fields:
        raise ValueError(f"{source_file} is missing key fields: {missing_key_fields}")
    return {
        **definition,
        "source_file": source_file,
        "source_format": "CSV",
        "encoding": "UTF-8-SIG",
        "record_count": count,
        "fields": fields,
        "godot_resource_path": None,
        "availability": "export_only",
        "notes": list(definition.get("limitations", [])),
    }


def database_datasets(summary: dict[str, Any]) -> list[dict[str, Any]]:
    result = []
    id_by_stem = {
        "Actors": ["@id"], "Classes": ["@id"], "Items": ["@id"],
        "Weapons": ["@id"], "Armors": ["@id"], "States": ["@id"],
        "Troops": ["@id"], "CommonEvents": ["@id"],
        "System": ["root_object_order"],
    }
    for file_info in summary.get("file_summaries", []):
        source_name = str(file_info.get("source", ""))
        stem = Path(source_name).stem
        project_source = f"数据库完整导出/{stem}.json"
        project_file = ROOT / project_source
        result.append({
            "dataset_id": f"database.{stem.lower()}",
            "domain": "database",
            "source_file": project_source,
            "source_rxdata": f"Data/{source_name}",
            "source_format": "JSON (Ruby Marshal-derived export)",
            "encoding": "UTF-8",
            "record_count": to_int(file_info.get("record_count", 0)),
            "indexed_slots": to_int(file_info.get("indexed_slots", 0)),
            "field_count": to_int(file_info.get("field_count", 0)),
            "primary_key": id_by_stem.get(stem, ["source_file", "root_object_order", "component_path"]),
            "fields": [str(f.get("field", "")) for f in file_info.get("fields", [])],
            "godot_resource_path": None,
            "availability": "export_only",
            "conversion": (
                "保留数组槽位和对象字段；数据库对象按原始@id关联。"
                if stem in id_by_stem else
                "保留文件、顶层对象顺序、组件路径和原始嵌套载荷；不推断自定义Challenge载荷中的ID语义。"
            ),
            "notes": (["空数组槽位也有意义；不可压缩数组后再把新序号当成原ID。"]
                      if stem not in {"System"} else ["System为单一根对象，不是可按ID查询的数据库数组。"]),
            "file_exists": project_file.is_file(),
            "size_bytes": project_file.stat().st_size if project_file.is_file() else None,
        })
    return result


def add_json_product(dataset_id: str, domain: str, rel_path: str, description: str,
                     primary_key: list[str], conversion: str, notes: list[str] | None = None) -> dict[str, Any]:
    path = PROJECT / rel_path
    data = read_json(path)
    record_count: int | None = None
    if isinstance(data, list):
        record_count = len(data)
    elif isinstance(data, dict):
        if isinstance(data.get("maps"), dict):
            record_count = len(data["maps"])
        elif isinstance(data.get("maps"), list):
            record_count = len(data["maps"])
    return {
        "dataset_id": dataset_id,
        "domain": domain,
        "source_file": f"ProjectNeverMore/{rel_path}",
        "source_format": "JSON",
        "encoding": "UTF-8",
        "record_count": record_count,
        "primary_key": primary_key,
        "godot_resource_path": "res://" + rel_path.replace("\\", "/"),
        "availability": "project_runtime_data",
        "description": description,
        "conversion": conversion,
        "notes": notes or [],
    }


def build_index() -> dict[str, Any]:
    database_summary_path = ROOT / "数据库完整导出" / "导出总览.json"
    relation_stats_path = ROOT / "章节地图关系分析" / "关系分析统计.json"
    asset_stats_path = ROOT / "原项目素材引用映射" / "素材引用统计.json"
    empty_stats_path = ROOT / "原项目素材引用映射" / "空素材字段判定统计.json"
    database_summary = read_json(database_summary_path)
    relation_stats = read_json(relation_stats_path)
    asset_stats = read_json(asset_stats_path)
    empty_stats = read_json(empty_stats_path)

    datasets = [add_csv_dataset(definition) for definition in CSV_DATASETS]
    extra_csvs = [
        ("relations.edges", "map_relation", "章节地图关系分析/地图关系边.csv", ["relation_type", "source_type", "source_id", "event_id", "page", "command_index"],
         "地图层级、固定/变量传送、公共事件调用和数据库引用边。",
         "source_id/target_id按来源域解释；动态目标由target_map_id_variable显式标记，不转成缺失地图。",
         ["地图关系来自静态指令扫描，Ruby脚本和运行时变量结果不能完整推断。"]),
        ("relations.unresolved", "map_relation", "章节地图关系分析/未解析地图引用.csv", ["issue_type", "source_type", "source_id", "event_id", "page", "command_index"],
         "静态无法解析或目标未在当前扫描数据中解析的地图引用。",
         "保留status和原始参数；动态变量引用与固定缺失目标分开处理。",
         ["固定目标578/580需核对项目数据边界；变量目标不等同于无效引用。"]),
        ("relations.chapter_map_stats", "map_relation", "章节地图关系分析/章节地图统计.csv", ["chapter_map_id"],
         "章节根节点与地图数量统计。", "地图ID保留为原始整数。", []),
        ("assets.object_references", "asset", "原项目素材引用映射/对象素材引用.csv", ["对象类型", "对象ID", "来源文件", "来源上下文", "字段"],
         "数据库和地图对象到 Graphics/Audio 素材的引用映射。",
         "以对象类型+原对象ID+来源上下文+字段作为引用身份；匹配状态和相对素材路径分开保留。",
         ["素材名同名匹配不验证图片内容；动态脚本路径不在静态字段映射中。"]),
        ("assets.enemy_map_sprites", "asset", "原项目素材引用映射/敌人地图角色形象映射.csv", ["地图ID", "事件ID", "事件页", "敌人ID"],
         "敌人ID通过地图事件映射到字符表、方向行和动画帧列。",
         "保留敌人ID和事件复合ID；字符表源路径不裁剪。",
         ["敌人数据库战斗图字段为空时仍可能有地图角色素材。"]),
        ("assets.animation_references", "asset", "原项目素材引用映射/动画ID素材关联.csv", ["引用对象类型", "引用对象ID", "动画ID"],
         "动画数据库ID到动画素材的关系。", "动画ID按原始整数保留，素材状态单独记录。", []),
        ("assets.map_tilesets", "asset", "原项目素材引用映射/地图图块集素材关联.csv", ["地图ID", "图块集ID"],
         "地图到Tileset/Autotile素材的关联。", "地图ID和图块集ID可分别连接地图和Tileset数据库。",
         ["具体Tile ID到象限区域见Godot自动图块演示索引；本表本身只关联素材文件。"]),
        ("assets.empty_classification", "asset", "原项目素材引用映射/空素材字段判定.csv", ["对象类型", "对象ID", "字段"],
         "空素材字段的分类结果。", "空字段保留为状态，不替换成猜测的素材名。", []),
        ("assets.file_inventory", "asset", "原项目素材引用映射/Graphics与Audio文件清单.csv", ["素材相对路径"],
         "源Graphics/Audio文件清单。", "路径相对原资源目录保留；Godot路径通过assets/Graphics下的素材名映射构造。", []),
    ]
    for dataset_id, domain, source, key, description, conversion, notes in extra_csvs:
        datasets.append(add_csv_dataset({
            "dataset_id": dataset_id, "domain": domain, "source_file": source,
            "primary_key": key, "foreign_keys": [], "description": description,
            "conversion": conversion, "limitations": notes,
        }))

    for filename in [
        "解析错误.csv", "未知对象与类型.csv", "引用异常.csv",
    ]:
        rel = f"数据库完整导出/{filename}"
        count, fields = csv_metadata(ROOT / rel)
        datasets.append({
            "dataset_id": f"database.diagnostics.{Path(filename).stem}",
            "domain": "diagnostic", "source_file": rel, "source_format": "CSV",
            "encoding": "UTF-8-SIG", "record_count": count, "fields": fields,
            "primary_key": [], "foreign_keys": [], "godot_resource_path": None,
            "availability": "audit_only",
            "description": "Marshal导出解析/未知类/引用检查审计数据。",
            "conversion": "只用于诊断，不作为游戏运行时记录。",
            "notes": [],
        })

    datasets.extend(database_datasets(database_summary))

    audit_csvs = [
        ("database.field_overview", "diagnostic", "数据库完整导出/记录数与字段概览.csv", ["source", "field"],
         "各导出数据库记录数、字段出现次数和字段概览。"),
        ("assets.reference_summary", "asset", "原项目素材引用映射/素材引用汇总.csv", ["素材目录", "匹配状态"],
         "按素材目录和匹配状态汇总素材引用数量。"),
    ]
    for dataset_id, domain, source, key, description in audit_csvs:
        datasets.append(add_csv_dataset({
            "dataset_id": dataset_id, "domain": domain, "source_file": source,
            "primary_key": key, "foreign_keys": [], "description": description,
            "conversion": "审计汇总表；具体引用记录仍以对应明细CSV为准。",
            "limitations": [],
        }))

    audit_jsons = [
        ("database.export_summary", "diagnostic", "数据库完整导出/导出总览.json",
         "数据库导出文件、数组槽位、解析错误和未知Marshal对象数量统计。"),
        ("database.parse_errors_json", "diagnostic", "数据库完整导出/解析错误.json",
         "解析错误的JSON格式审计报告。"),
        ("database.unknown_objects_json", "diagnostic", "数据库完整导出/未知对象与类型.json",
         "未知Marshal类/类型的JSON格式审计报告，包含文件偏移和对象路径。"),
        ("database.reference_anomalies_json", "diagnostic", "数据库完整导出/引用异常.json",
         "数据库引用异常的JSON格式审计报告。"),
        ("relations.statistics", "map_relation", "章节地图关系分析/关系分析统计.json",
         "地图层级、章节根、固定/动态转场、公共事件引用及未解析关系统计。"),
        ("assets.reference_statistics", "asset", "原项目素材引用映射/素材引用统计.json",
         "素材引用匹配、地图Tileset和敌人地图精灵映射统计。"),
        ("assets.empty_field_statistics", "asset", "原项目素材引用映射/空素材字段判定统计.json",
         "空素材字段分类计数及解释说明。"),
    ]
    for dataset_id, domain, source, description in audit_jsons:
        path = ROOT / source
        data = read_json(path)
        record_count = len(data) if isinstance(data, list) else None
        datasets.append({
            "dataset_id": dataset_id, "domain": domain, "source_file": source,
            "source_format": "JSON", "encoding": "UTF-8", "record_count": record_count,
            "fields": list(data.keys()) if isinstance(data, dict) else [],
            "primary_key": [], "foreign_keys": [], "godot_resource_path": None,
            "availability": "audit_only", "description": description,
            "conversion": "审计/统计数据，不作为运行时对象数据库。",
            "notes": [], "size_bytes": path.stat().st_size,
        })

    product_defs = [
        ("runtime.database_records", "database", "data/rmxp_runtime_database.json", "按RMXP原始ID索引的运行时数据库查询表，含Skills/Animations字段投影。",
         ["table_name", "legacy_id"], "数组槽位不压缩；原字段和动画Table十六进制载荷保留，技能字符串编码尚未核验；敌人额外提供加载后属性与逐敌人技能参数来源。"),
        ("runtime.asset_preview_catalog", "asset", "data/rmxp_asset_preview_catalog.json", "地图7的角色/敌人帧动画素材与原始Actor、敌人、事件ID追溯目录。",
         ["legacy_actor_id", "legacy_map_id", "legacy_event_id", "legacy_enemy_id"], "演示预览子集；玩家摆放坐标为展示布局，图片和敌人位置连接到原素材映射与地图事件导出。"),
        ("runtime.forest_slice", "prototype", "data/forest_slice.json", "第一章54张地图的碰撞辅助数据与敌人事件ID引用。",
         ["legacy_map_id", "event_id", "enemy_id"], "不复制敌人属性；名称、属性、技能和Actor字段由数据库仓库按RMXP ID查询。"),
        ("runtime.chapter1_demo_profile", "prototype", "data/chapter1_demo_profile.json", "第一章演示的地图/事件/Actor原始ID和运行时起始状态。",
         ["chapter_root_map_id", "start_map_id", "actor_id"], "场景配置只存引用ID和当前运行状态，不保存敌人/物品/技能数据库副本。"),
        ("runtime.rmxp_event_slice", "event", "data/rmxp_event_slice.json", "第一章地图树及其可达公共事件的静态事件命令切片。",
         ["map_id", "event_id", "page", "source_index", "common_event_id"], "区分地图事件和公共事件命名空间；脚本字符串只作为审计文本。"),
        ("runtime.autotile_demo", "map", "data/rmxp_xp_autotile_demo.json", "第一章54张地图的三层Tile ID和自动图块槽位。",
         ["legacy_map_id", "layer", "x", "y", "tile_id"], "按Tileset ID和XP形状映射直接引用原素材；碰撞辅助数据在forest_slice。"),
        ("runtime.autotile_shape_mapping", "map", "data/rmxp_xp_autotile_mapping.json", "48种XP自动图块形状的四象限源图区域映射。",
         ["shape"], "每个shape映射四个象限；动画时长并非导出数据可确认字段。"),
        ("runtime.battle_effect_examples", "battle", "data/battle_effect_examples.json", "持续状态、多目标、被动和战后回调的扩展示例配置。",
         ["effect_type", "event_name"], "独立示例配置，不是原项目技能数据，不自动修改林地演示数值。"),
    ]
    for definition in product_defs:
        datasets.append(add_json_product(*definition))

    map_stats = {
        "maps": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.overview"),
        "events": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.events"),
        "event_pages": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.event_pages"),
        "map_commands": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.event_commands"),
        "nonzero_map_tiles": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.tile_layers"),
        "tilesets": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.tilesets"),
        "tileset_property_rows": next(d["record_count"] for d in datasets if d["dataset_id"] == "maps.tileset_properties"),
    }
    enemy_base = next(d for d in datasets if d["dataset_id"] == "enemies.catalog")
    enemy_csv_path = ROOT / str(enemy_base["source_file"])
    empty_battler_count = 0
    enemy_ids = set()
    with enemy_csv_path.open("r", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            enemy_ids.add(row.get("怪物ID", ""))
            if not row.get("战斗图", "").strip():
                empty_battler_count += 1

    relation_unresolved = relation_stats.get("unresolved_by_type", {})
    raw_source_coverage = [
        {"source_rxdata": "Data/MapInfos.rxdata", "status": "projected_export", "datasets": ["maps.overview", "relations.edges"], "note": "地图ID、名称/层级等已投影导出；不是原始Marshal对象副本。"},
        {"source_rxdata": "Data/MapXXX.rxdata", "status": "projected_export", "datasets": ["maps.overview", "maps.events", "maps.event_pages", "maps.event_commands", "maps.tile_layers"], "note": "全地图静态切片在地图数据导出目录；地图指令参数和字符串保留为导出字段。"},
        {"source_rxdata": "Data/Tilesets.rxdata", "status": "projected_export", "datasets": ["maps.tilesets", "maps.tileset_properties", "assets.map_tilesets"], "note": "Tileset素材名、自动图块槽位与通行属性已投影；不重建原始对象图。"},
        {"source_rxdata": "Data/Enemies.rxdata", "status": "projected_export_with_script_audit", "datasets": ["enemies.catalog", "enemies.skill_parameters", "enemies.skill_references", "enemies.script_overrides", "enemies.explicit_overrides"], "note": "基础数据库字段与静态识别的脚本覆盖分表保存；动态Ruby计算未必可静态归并。"},
        {"source_rxdata": "Data/Actors.rxdata, Classes.rxdata, Items.rxdata, Weapons.rxdata, Armors.rxdata, States.rxdata, Troops.rxdata, CommonEvents.rxdata, System.rxdata", "status": "projected_export", "datasets": ["database.actors", "database.classes", "database.items", "database.weapons", "database.armors", "database.states", "database.troops", "database.commonevents", "database.system"], "note": "原始ID/数组槽位和字段已导出为JSON；Challenge文件另保留为源定位和嵌套载荷。"},
        {"source_rxdata": "Data/Skills.rxdata", "status": "parsed_runtime_projection_encoding_unverified", "datasets": ["database.skills", "enemies.skill_parameters", "enemies.skill_references", "enemies.skill_loadouts"], "note": "保留原数组ID和Marshal字段；字符串编码尚未核验，Ruby名称参数不会执行。"},
        {"source_rxdata": "Data/Animations.rxdata", "status": "parsed_runtime_projection_raw_tables_preserved", "datasets": ["database.animations", "assets.animation_references"], "note": "保留原始帧/时序Marshal字段和Table十六进制载荷，尚未转换成Godot动画资源。"},
        {"source_rxdata": "Data/Scripts.rxdata", "status": "code_not_runtime_export", "datasets": ["enemies.script_overrides", "enemies.script_name_candidates", "enemies.explicit_overrides", "maps.event_commands"], "note": "仅脚本扫描命中和事件脚本文本审计；未将整个RGSS脚本库转换为Godot运行逻辑。"},
    ]
    event_product = read_json(PROJECT / "data" / "rmxp_event_slice.json")
    event_map_commands = sum(
        len(page.get("commands", []))
        for map_item in event_product.get("maps", {}).values()
        for event in map_item
        for page in event.get("pages", [])
    )
    event_common_commands = sum(
        len(event.get("commands", []))
        for event in event_product.get("common_events", {}).values()
    )

    known_gaps = [
        {
            "id": "marshal_unknown_classes",
            "severity": "review",
            "summary": f"数据库完整导出记录了{database_summary.get('unknown_object_count', 0)}个非白名单Marshal对象类型。",
            "action": "仅对所选章节实际依赖的对象补解析；未知类型报告保留偏移和对象路径。",
        },
        {
            "id": "map_relation_unresolved",
            "severity": "review",
            "summary": f"静态地图关系分析有{relation_stats.get('unresolved_count', 0)}条未解析引用。",
            "details": {
                "unresolved_by_type": relation_unresolved,
                "fixed_map_ids_not_in_scan": relation_stats.get("unresolved_fixed_map_ids", []),
                "dynamic_map_id_variables": relation_stats.get("dynamic_map_id_variables", []),
            },
            "action": "固定目标578/580先核对扫描边界；运行时变量引用与固定缺失目标分开处理。",
        },
        {
            "id": "asset_reference_gaps",
            "severity": "review",
            "summary": "静态素材名映射存在空字段、缺失文件和跨目录候选。",
            "details": {
                "reference_rows": asset_stats.get("reference_rows"),
                "status_counts": asset_stats.get("status_counts", {}),
                "enemy_ids_with_empty_battler": empty_battler_count,
                "enemy_ids_total": len(enemy_ids),
            },
            "action": "参考空素材分类和敌人地图角色图像映射；空值不自动猜素材。",
        },
        {
            "id": "ruby_event_scripts",
            "severity": "unsupported_runtime_semantics",
            "summary": "事件指令355/655和动态Ruby逻辑保留原文，但不会由Godot运行器eval。",
            "details": {"event_slice_map_commands": event_map_commands,
                        "event_slice_reachable_common_commands": event_common_commands},
            "action": "只将所选流程实际需要的脚本行为逐项移植成受控命令/处理器，并保留来源位置。",
        },
        {
            "id": "export_scope",
            "severity": "scope",
            "summary": "CSV/JSON导出是静态快照；脚本覆盖、运行时地图变量和未知Marshal载荷不会自动成为确定行为。",
            "action": "每个迁移数据保留source_file、legacy_id和source context，避免把推断结果冒充原始字段。",
        },
    ]

    return {
        "schema_version": 1,
        "index_id": "nevermore.rmxp_migration_catalog",
        "workspace_relative_root": ".",
        "generated_by": "ProjectNeverMore/tools/build_migration_index.py",
        "encoding": "UTF-8",
        "id_contracts": [
            {"domain": "map", "key": ["map_id"], "source_field": "地图ID", "type": "integer"},
            {"domain": "map_event", "key": ["map_id", "event_id"], "source_fields": ["地图ID", "事件ID"], "type": "integer composite"},
            {"domain": "event_page", "key": ["map_id", "event_id", "page"], "source_fields": ["地图ID", "事件ID", "页面"], "type": "integer composite"},
            {"domain": "event_command", "key": ["map_id", "event_id", "page", "source_index"], "source_fields": ["地图ID", "事件ID", "页面", "指令序号"], "type": "integer composite"},
            {"domain": "database_record", "key": ["@id"], "source_field": "@id", "type": "integer", "notes": "数组槽位空洞保留；不要将压缩后的列表下标重新解释为原ID。"},
            {"domain": "enemy", "key": ["enemy_id"], "source_field": "怪物ID", "type": "integer"},
            {"domain": "tile_cell", "key": ["map_id", "x", "y", "layer"], "source_fields": ["地图ID", "X", "Y", "层"], "type": "integer composite", "tile_field": "图块ID"},
            {"domain": "asset_reference", "key": ["object_type", "object_id", "source_file", "source_context", "field"], "source_fields": ["对象类型", "对象ID", "来源文件", "来源上下文", "字段"], "type": "composite"},
            {"domain": "challenge_payload", "key": ["source_file", "root_object_order", "component_path"], "type": "source locator", "notes": "自定义载荷中未验证的数字不推断为数据库ID。"},
        ],
        "summary": {
            **map_stats,
            "enemy_records": enemy_base["record_count"],
            "enemy_skill_rows": next(d["record_count"] for d in datasets if d["dataset_id"] == "enemies.skill_parameters"),
            "database_files_exported": database_summary.get("files_exported"),
            "database_record_count": database_summary.get("total_record_count"),
            "database_indexed_slots": database_summary.get("total_indexed_slots"),
            "database_parse_errors": database_summary.get("parse_error_count"),
            "unknown_marshal_object_count": database_summary.get("unknown_object_count"),
            "asset_reference_rows": asset_stats.get("reference_rows"),
            "asset_reference_status_counts": asset_stats.get("status_counts", {}),
            "map_relation_rows": relation_stats.get("relation_rows"),
            "map_unresolved_reference_count": relation_stats.get("unresolved_count"),
            "raw_source_coverage_count": len(raw_source_coverage),
        },
        "groups": [
            {"group_id": "map_and_events", "dataset_ids": [d["dataset_id"] for d in datasets if d["domain"] in {"map", "event"} and not d["dataset_id"].startswith("runtime.")]},
            {"group_id": "enemy", "dataset_ids": [d["dataset_id"] for d in datasets if d["domain"] == "enemy"]},
            {"group_id": "database", "dataset_ids": [d["dataset_id"] for d in datasets if d["domain"] == "database"]},
            {"group_id": "relations", "dataset_ids": [d["dataset_id"] for d in datasets if d["domain"] == "map_relation"]},
            {"group_id": "assets", "dataset_ids": [d["dataset_id"] for d in datasets if d["domain"] == "asset"]},
            {"group_id": "godot_runtime_products", "dataset_ids": [d["dataset_id"] for d in datasets if d["dataset_id"].startswith("runtime.")]},
        ],
        "datasets": datasets,
        "raw_source_coverage": raw_source_coverage,
        "known_gaps": known_gaps,
        "source_notes": [
            "source_file路径相对于工作区根目录；godot_resource_path仅在文件确实位于ProjectNeverMore内时提供。",
            "来源导出目录位于Godot项目之外，不应直接拼成res://路径；需要运行时读取时应通过生成器复制所需子集到data/。",
            "本索引是目录与关联键说明，不替代完整原始CSV/JSON，也不修改源导出。",
        ],
    }


def render_markdown(index: dict[str, Any]) -> str:
    lines = [
        "# RMXP 迁移数据目录",
        "",
        "本目录描述项目根目录中已有的RMXP静态导出及其Godot运行时子集。原始ID、来源文件和复合键约定以 `data/migration_index.json` 为机器可读版本。",
        "",
        "## 快速统计",
        "",
        "| 项目 | 数量 |",
        "|---|---:|",
    ]
    labels = [
        ("地图", "maps"), ("地图事件", "events"), ("事件页", "event_pages"),
        ("地图事件指令", "map_commands"), ("非空图块层单元", "nonzero_map_tiles"),
        ("Tileset", "tilesets"), ("图块属性行", "tileset_property_rows"),
        ("敌人记录", "enemy_records"), ("敌人技能参数行", "enemy_skill_rows"),
        ("完整数据库文件", "database_files_exported"), ("数据库记录/根对象", "database_record_count"),
        ("数据库数组槽位", "database_indexed_slots"), ("未知Marshal对象", "unknown_marshal_object_count"),
        ("素材引用行", "asset_reference_rows"), ("地图关系边", "map_relation_rows"),
        ("未解析地图引用", "map_unresolved_reference_count"),
    ]
    for label, key in labels:
        lines.append(f"| {label} | {index['summary'].get(key, '—')} |")
    lines.extend([
        "",
        "## 数据集",
        "",
        "| 数据集ID | 来源 | 条数 | 主键/关联键 | Godot资源路径 |",
        "|---|---|---:|---|---|",
    ])
    for dataset in index["datasets"]:
        key = "+".join(dataset.get("primary_key", [])) or "—"
        path = dataset.get("godot_resource_path") or "源导出（项目外）"
        lines.append(f"| `{dataset['dataset_id']}` | `{dataset['source_file']}` | {dataset.get('record_count', '—')} | `{key}` | `{path}` |")
    lines.extend([
        "",
        "## ID与关联规则",
        "",
    ])
    for contract in index["id_contracts"]:
        fields = ", ".join(contract.get("source_fields", [contract.get("source_field", "")]))
        note = f"；{contract['notes']}" if contract.get("notes") else ""
        lines.append(f"- **{contract['domain']}**：`{' + '.join(contract['key'])}` ← `{fields}`{note}")
    lines.extend(["", "## 已知缺口和处理建议", ""])
    for gap in index["known_gaps"]:
        lines.append(f"- **{gap['id']}**（{gap['severity']}）：{gap['summary']} {gap['action']}")
    lines.extend(["", "## RXDATA源文件覆盖状态", "", "| 原文件 | 状态 | 已有索引数据集 | 说明 |", "|---|---|---|---|"])
    for coverage in index.get("raw_source_coverage", []):
        datasets = ", ".join(f"`{item}`" for item in coverage["datasets"]) or "—"
        lines.append(f"| `{coverage['source_rxdata']}` | `{coverage['status']}` | {datasets} | {coverage['note']} |")
    lines.extend([
        "",
        "## Godot数据读取约定",
        "",
        "- 运行时从 `res://data/migration_index.json` 读取目录；每个数据集的 `godot_resource_path` 仅指项目内已存在的JSON。",
        "- `source_file` 相对工作区根目录定位，只用于开发工具、导入器和审计；不是 `res://` 资源路径。",
        "- 运行时数据应以显式字段保留 `legacy_id` 或复合来源键；不要把压缩数组的新下标当成RMXP ID。",
        "- 需要新数据时，按范围生成到 `ProjectNeverMore/data/`，并将生成器和来源追踪一并纳入版本管理。",
        "",
    ])
    return "\n".join(lines)


def main() -> None:
    index = build_index()
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_MD.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    OUT_MD.write_text(render_markdown(index), encoding="utf-8")
    print(f"Wrote {OUT_JSON.relative_to(ROOT)} ({len(index['datasets'])} datasets)")
    print(f"Wrote {OUT_MD.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
