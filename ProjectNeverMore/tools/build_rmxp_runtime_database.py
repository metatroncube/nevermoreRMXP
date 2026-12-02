#!/usr/bin/env python3
"""Create compact Godot runtime lookup tables from the read-only RMXP exports."""

from __future__ import annotations

import csv
import json
from pathlib import Path
import runpy
from typing import Any


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
OUTPUT = PROJECT / "data" / "rmxp_runtime_database.json"

TABLE_SOURCES = {
    "actors": "Actors",
    "classes": "Classes",
    "items": "Items",
    "weapons": "Weapons",
    "armors": "Armors",
    "states": "States",
    "troops": "Troops",
}


def marshal_indexed_table(name: str) -> dict[str, Any]:
    parser_path = ROOT / "export_remaining_databases.py"
    parser = runpy.run_path(str(parser_path), run_name="_rmxp_marshal_exporter")
    source_path = ROOT / "Data" / f"{name}.rxdata"
    root, _typed, errors = parser["parse_single_file"](source_path)
    if errors:
        raise ValueError(f"{name}.rxdata parse errors: {errors}")
    if not isinstance(root, list):
        raise TypeError(f"{name}.rxdata root is not an indexed array")
    records: dict[str, dict[str, Any]] = {}
    empty_slots: list[int] = []
    for record_id, raw in enumerate(root):
        if raw is None:
            empty_slots.append(record_id)
            continue
        if not isinstance(raw, dict) or raw.get("__class__") not in {"RPG::Skill", "RPG::Animation"}:
            raise TypeError(f"Unexpected {name} record in slot {record_id}")
        normalized = {key.removeprefix("@"): value for key, value in raw.items() if key.startswith("@")}
        record: dict[str, Any] = {"legacy_id": record_id, "fields": raw, "normalized": normalized}
        if name == "Skills":
            record["normalized"].update({
                "scope_id": int(raw.get("@scope", 0)),
                "occasion_id": int(raw.get("@occasion", 0)),
                "power": int(raw.get("@power", 0)),
                "sp_cost": int(raw.get("@sp_cost", 0)),
                "hit": int(raw.get("@hit", 0)),
                "variance": int(raw.get("@variance", 0)),
                "animation1_id": int(raw.get("@animation1_id", 0)),
                "animation2_id": int(raw.get("@animation2_id", 0)),
                "common_event_id": int(raw.get("@common_event_id", 0)),
            })
        records[str(record_id)] = record
    return {
        "status": "available_raw_fields_encoding_unverified",
        "source_export": None,
        "source_rxdata": f"Data/{name}.rxdata",
        "storage": "indexed_array_marshaled_projection",
        "record_count": len(records),
        "indexed_slots": len(root),
        "empty_slot_ids": empty_slots,
        "field_text_encoding": "parser_output_unverified_preserved_verbatim",
        "records": records,
    }


def integer(value: Any, default: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def indexed_table(name: str, source_stem: str) -> dict[str, Any]:
    source_rel = f"数据库完整导出/{source_stem}.json"
    data = json.loads((ROOT / source_rel).read_text(encoding="utf-8"))
    records: dict[str, dict[str, Any]] = {}
    empty_slots: list[int] = []
    for slot in data.get("records", []):
        record_id = int(slot["id"])
        value = slot.get("value")
        if value is None:
            empty_slots.append(record_id)
            continue
        records[str(record_id)] = {"legacy_id": record_id, "fields": value}
    return {
        "status": "available",
        "source_export": source_rel,
        "source_rxdata": f"Data/{source_stem}.rxdata",
        "storage": "indexed_array",
        "record_count": len(records),
        "indexed_slots": int(data.get("indexed_slots", len(data.get("records", [])))),
        "empty_slot_ids": empty_slots,
        "records": records,
    }


def enemy_table() -> dict[str, Any]:
    source_rel = "敌人数据导出/敌人基础属性.csv"
    records: dict[str, dict[str, Any]] = {}
    with (ROOT / source_rel).open("r", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            enemy_id = integer(row.get("怪物ID"), -1)
            if enemy_id < 0:
                continue
            load_hp = integer(row.get("Load后生命"), integer(row.get("基础生命")))
            load_attack = integer(row.get("Load后攻击"), integer(row.get("基础攻击")))
            load_defense = integer(row.get("Load后防御"), integer(row.get("基础防御")))
            records[str(enemy_id)] = {
                "legacy_id": enemy_id,
                "name": row.get("怪物名", ""),
                "attributes": {
                    "hp": load_hp,
                    "attack": load_attack,
                    "defense": load_defense,
                    "magic_defense": integer(row.get("基础魔防")),
                    "level": integer(row.get("基础等级")),
                    "agility": integer(row.get("基础敏捷")),
                    "speed": integer(row.get("Load后攻速"), integer(row.get("基础敏捷"))),
                    "evasion": integer(row.get("基础回避")),
                },
                "source_fields": row,
                "attribute_source": "Load后字段优先；空值回退基础字段。脚本覆盖证据和原文仍在来源CSV独立列中。",
            }
    skill_rows: dict[str, list[dict[str, Any]]] = {}
    skill_rel = "敌人数据导出/敌人技能与参数.csv"
    with (ROOT / skill_rel).open("r", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            enemy_id = integer(row.get("怪物ID"), -1)
            if enemy_id < 0:
                continue
            enemy_skills = skill_rows.setdefault(str(enemy_id), [])
            enemy_skills.append({
                "skill_id": integer(row.get("技能ID"), -1),
                "order": len(enemy_skills),
                "skill_name_source": row.get("技能名", ""),
                "scope_source": row.get("技能范围", ""),
                "database_mark": row.get("数据库标记", ""),
                "parameter_index": row.get("怪物名参数序号", ""),
                "parameter_raw": row.get("怪物名参数原文", ""),
                "parameter_status": row.get("参数状态", ""),
                "script_name_parameters_raw": row.get("脚本名称参数原文", ""),
                "script_parameter_source": row.get("脚本参数来源", ""),
                "description_source": row.get("技能说明原文", ""),
            })
    for enemy_id, record in records.items():
        record["skills"] = skill_rows.get(enemy_id, [])
        record["skill_source_export"] = skill_rel
    return {
        "status": "available_with_script_audit_and_skill_loadouts",
        "source_export": source_rel,
        "source_rxdata": "Data/Enemies.rxdata",
        "storage": "id_keyed_csv_projection",
        "record_count": len(records),
        "indexed_slots": None,
        "empty_slot_ids": [],
        "records": records,
    }


def main() -> None:
    tables = {name: indexed_table(name, source) for name, source in TABLE_SOURCES.items()}
    system_rel = "数据库完整导出/System.json"
    system = json.loads((ROOT / system_rel).read_text(encoding="utf-8"))
    system_root = system.get("root")
    tables["system"] = {
        "status": "available",
        "source_export": system_rel,
        "source_rxdata": "Data/System.rxdata",
        "storage": "singleton_root",
        "record_count": 1 if system_root is not None else 0,
        "indexed_slots": None,
        "empty_slot_ids": [],
        "records": {"root": {"fields": system_root}} if system_root is not None else {},
    }
    tables["enemies"] = enemy_table()
    tables["skills"] = marshal_indexed_table("Skills")
    tables["animations"] = marshal_indexed_table("Animations")

    payload = {
        "schema_version": 2,
        "source": "Generated from existing read-only database exports; raw exports are not modified.",
        "id_contract": "Records are keyed by original RMXP ID; empty indexed-array slots are listed separately and IDs are never compacted.",
        "tables": tables,
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    totals = sum(table["record_count"] for table in tables.values())
    print(f"Wrote {OUTPUT.relative_to(ROOT)} ({len(tables)} tables, {totals} records/root objects)")


if __name__ == "__main__":
    main()
