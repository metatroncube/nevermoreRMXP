#!/usr/bin/env python3
"""Export an auditable event slice and command-coverage report for the chapter-one map slice."""

from __future__ import annotations

import csv
import json
from collections import Counter, defaultdict
from pathlib import Path
from rmxp_chapter import chapter_map_ids


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
MAP_IDS = chapter_map_ids(ROOT / "地图数据导出" / "地图概览.csv")
COMMAND_NAMES = {
    0: "结束/空指令",
    101: "显示文字",
    102: "显示选项",
    103: "数值输入",
    104: "姓名输入",
    106: "等待",
    105: "等待",
    108: "注释",
    111: "条件分歧",
    112: "循环",
    113: "循环中断",
    115: "事件中止",
    116: "删除事件",
    117: "调用公共事件",
    118: "标签",
    119: "跳转标签",
    121: "操作开关",
    122: "操作变量",
    123: "操作独立开关",
    125: "增减金钱",
    126: "增减物品",
    127: "增减武器",
    128: "增减防具",
    201: "场所移动",
    355: "脚本",
    401: "文字内容",
    402: "选项分支",
    403: "取消选项分支",
    404: "选项分歧结束",
    408: "注释续行",
    411: "否则",
    412: "条件分歧结束",
    413: "循环以上",
    655: "脚本续行",
}
IMPLEMENTED_COMMANDS = {
    0, 101, 102, 103, 104, 106, 108, 111, 112, 113, 115, 116, 117, 118, 119, 121, 122,
    123, 125, 126, 127, 128, 201, 401, 402, 403, 404, 408, 411, 412, 413,
}


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def parse_params(raw: str, where: str) -> list[object]:
    try:
        value = json.loads(raw or "[]")
    except json.JSONDecodeError as error:
        raise ValueError(f"Invalid parameter JSON at {where}: {error}") from error
    if not isinstance(value, list):
        raise ValueError(f"Parameters are not a list at {where}")
    return value


def command_record(
    source_type: str,
    source_id: int,
    source_name: str,
    page: int | None,
    index: int,
    indent: int,
    code: int,
    params: list[object],
    source_text: str = "",
    command_type: str = "",
) -> dict[str, object]:
    return {
        "source_type": source_type,
        "source_id": source_id,
        "source_name": source_name,
        "page": page,
        "source_index": index,
        "indent": indent,
        "code": code,
        "command_type": COMMAND_NAMES.get(code, command_type or f"未知指令 {code}"),
        "params": params,
        "source_text": source_text,
    }


def collect_dependencies(command: dict[str, object]) -> dict[str, set[object]]:
    code = int(command["code"])
    params = command["params"]
    dependencies: dict[str, set[object]] = {
        "switches": set(),
        "variables": set(),
        "self_switches": set(),
        "common_events": set(),
        "map_ids": set(),
        "map_id_variables": set(),
        "transfer_variables": set(),
        "items": set(),
        "weapons": set(),
        "armors": set(),
    }
    if code == 111 and len(params) > 1:
        condition = int(params[0])
        if condition == 0:
            dependencies["switches"].add(int(params[1]))
        elif condition == 1:
            dependencies["variables"].add(int(params[1]))
        elif condition == 2:
            dependencies["self_switches"].add(str(params[1]))
    elif code == 121 and len(params) >= 2:
        dependencies["switches"].update(range(int(params[0]), int(params[1]) + 1))
    elif code == 122 and len(params) >= 5:
        dependencies["variables"].update(range(int(params[0]), int(params[1]) + 1))
        if int(params[3]) == 1:
            dependencies["variables"].add(int(params[4]))
    elif code == 123 and params:
        dependencies["self_switches"].add(str(params[0]))
    elif code == 117 and params:
        dependencies["common_events"].add(int(params[0]))
    elif code == 201 and len(params) >= 2:
        if int(params[0]) == 0:
            dependencies["map_ids"].add(int(params[1]))
        else:
            dependencies["map_id_variables"].add(int(params[1]))
            variable_ids = [int(value) for value in params[1:4]]
            dependencies["transfer_variables"].update(variable_ids)
            dependencies["variables"].update(variable_ids)
    elif code == 126 and params:
        dependencies["items"].add(int(params[0]))
    elif code == 127 and params:
        dependencies["weapons"].add(int(params[0]))
    elif code == 128 and params:
        dependencies["armors"].add(int(params[0]))
    return dependencies


def parse_page_conditions(raw: str, where: str) -> dict[str, object]:
    try:
        value = json.loads(raw or "{}")
    except json.JSONDecodeError as error:
        raise ValueError(f"Invalid page condition JSON at {where}: {error}") from error
    if not isinstance(value, dict):
        raise ValueError(f"Page conditions are not an object at {where}")
    return {
        "switch1_valid": bool(value.get("@switch1_valid", False)),
        "switch1_id": int(value.get("@switch1_id", 0)),
        "switch2_valid": bool(value.get("@switch2_valid", False)),
        "switch2_id": int(value.get("@switch2_id", 0)),
        "variable_valid": bool(value.get("@variable_valid", False)),
        "variable_id": int(value.get("@variable_id", 0)),
        "variable_value": int(value.get("@variable_value", 0)),
        "self_switch_valid": bool(value.get("@self_switch_valid", False)),
        "self_switch_ch": str(value.get("@self_switch_ch", "")),
    }


def source_key(command: dict[str, object]) -> str:
    if command["source_type"] == "map_event":
        return (
            f'map={command["source_map_id"]};event={command["source_id_event"]};'
            f'page={command["page"]}'
        )
    return f'common_event={command["source_id"]}'


def main() -> None:
    exports = ROOT / "地图数据导出"
    map_command_rows = read_csv(exports / "地图事件指令.csv")
    map_commands: list[dict[str, object]] = []
    for row in map_command_rows:
        map_id = int(row["地图ID"])
        if map_id not in MAP_IDS:
            continue
        event_id = int(row["事件ID"])
        page = int(row["页面"])
        index = int(row["指令序号"])
        where = f"Map{map_id}:event{event_id}:page{page}:index{index}"
        command = command_record(
            "map_event",
            event_id,
            row["事件名"],
            page,
            index,
            int(row["缩进"]),
            int(row["指令码"]),
            parse_params(row["参数JSON"], where),
            row["字符串原文"],
            row["指令类型"],
        )
        command["source_map_id"] = map_id
        command["source_id_event"] = event_id
        command["event_name"] = row["事件名"]
        map_commands.append(command)
    common_file = json.loads(
        (ROOT / "数据库完整导出" / "CommonEvents.json").read_text(encoding="utf-8")
    )
    all_common_events = {
        int(record["id"]): record["value"]
        for record in common_file["records"]
        if record.get("id") and isinstance(record.get("value"), dict)
    }
    direct_calls = {
        int(command["params"][0])
        for command in map_commands
        if command["code"] == 117 and command["params"]
    }
    reachable: set[int] = set()
    missing_common_ids: set[int] = set()
    pending = list(sorted(direct_calls, reverse=True))
    while pending:
        common_id = pending.pop()
        if common_id in reachable:
            continue
        common = all_common_events.get(common_id)
        if common is None:
            missing_common_ids.add(common_id)
            continue
        reachable.add(common_id)
        for event_command in common.get("@list", []) or []:
            if not isinstance(event_command, dict) or event_command.get("@code") != 117:
                continue
            params = event_command.get("@parameters", []) or []
            if params and int(params[0]) not in reachable:
                pending.append(int(params[0]))

    common_commands: list[dict[str, object]] = []
    for common_id in sorted(reachable):
        common = all_common_events[common_id]
        for index, event_command in enumerate(common.get("@list", []) or []):
            if not isinstance(event_command, dict):
                raise ValueError(f"Unexpected CommonEvent {common_id} command at index {index}")
            params = event_command.get("@parameters", []) or []
            code = int(event_command.get("@code", 0))
            where = f"CommonEvent{common_id}:index{index}"
            source_text = str(params[0]) if code in (355, 655) and params else ""
            common_commands.append(command_record(
                "common_event",
                common_id,
                str(common.get("@name", "")),
                None,
                index,
                int(event_command.get("@indent", 0)),
                code,
                params,
                source_text,
            ))

    scopes = {
        "map_event": map_commands,
        "reachable_common_event": common_commands,
    }
    coverage_rows: list[dict[str, object]] = []
    report_dependencies: dict[str, set[int]] = defaultdict(set)
    script_strings: list[dict[str, object]] = []
    all_command_counts: dict[str, Counter[int]] = {}
    for scope, commands in scopes.items():
        counts = Counter(int(command["code"]) for command in commands)
        all_command_counts[scope] = counts
        by_code_dependencies: dict[int, dict[str, set[int]]] = defaultdict(
            lambda: defaultdict(set)
        )
        by_code_sources: dict[int, set[str]] = defaultdict(set)
        for command in commands:
            code = int(command["code"])
            by_code_sources[code].add(source_key(command))
            for name, ids in collect_dependencies(command).items():
                by_code_dependencies[code][name].update(ids)
                report_dependencies[name].update(ids)
            if code in (355, 655):
                script_strings.append({
                    "scope": scope,
                    "source_type": command["source_type"],
                    "source_map_id": command.get("source_map_id"),
                    "event_id": command.get("source_id_event"),
                    "page": command["page"],
                    "common_event_id": command["source_id"] if scope == "reachable_common_event" else None,
                    "source_index": command["source_index"],
                    "code": code,
                    "text": command["source_text"],
                })
        for code, count in sorted(counts.items()):
            deps = by_code_dependencies[code]
            coverage_rows.append({
                "scope": scope,
                "code": code,
                "command_type": next(
                    (str(command["command_type"]) for command in commands if int(command["code"]) == code),
                    COMMAND_NAMES.get(code, f"未知指令 {code}"),
                ),
                "occurrences": count,
                "source_event_pages": len(by_code_sources[code]),
                "switch_ids": sorted(deps.get("switches", set())),
                "variable_ids": sorted(deps.get("variables", set())),
                "self_switch_ids": sorted(deps.get("self_switches", set())),
                "common_event_ids": sorted(deps.get("common_events", set())),
                "fixed_map_ids": sorted(deps.get("map_ids", set())),
                "map_id_variable_ids": sorted(deps.get("map_id_variables", set())),
                "transfer_variable_ids": sorted(deps.get("transfer_variables", set())),
                "item_ids": sorted(deps.get("items", set())),
                "weapon_ids": sorted(deps.get("weapons", set())),
                "armor_ids": sorted(deps.get("armors", set())),
                "has_script_string": code in (355, 655),
                "implementation_status": (
                    "switch_variable_self_switch_conditions"
                    if code == 111
                    else "implemented"
                    if code in IMPLEMENTED_COMMANDS
                    else "whole_loop_safe_skip"
                    if code == 112
                    else "logged_safe_skip"
                ),
            })

    map_payload: dict[str, object] = {
        "schema_version": 2,
        "source": "Existing RMXP CSV exports and CommonEvents.json",
        "map_ids": list(MAP_IDS),
        "maps": {},
        "common_events": {},
        "missing_common_event_ids": sorted(missing_common_ids),
    }
    map_event_rows = read_csv(exports / "地图事件.csv")
    map_page_rows = read_csv(exports / "地图事件页面.csv")
    appearance_rows = read_csv(ROOT / "原项目素材引用映射" / "敌人地图角色形象映射.csv")
    appearance_by_event = {
        (int(row["地图ID"]), int(row["事件ID"])): {
            "enemy_id": int(row["敌人ID"]),
            "asset_name": row.get("角色素材名", ""),
            "asset_path": (
                "res://assets/Graphics/%s" % row.get("角色素材路径", "")
                if row.get("角色素材路径", "")
                else ""
            ),
            "row": int(row.get("精灵表形象行", 0) or 0),
            "direction": int(row.get("事件方向", 2) or 2),
            "source": row.get("映射来源", ""),
        }
        for row in appearance_rows
        if row.get("地图ID", "").isdigit() and row.get("事件ID", "").isdigit()
    }
    event_metadata: dict[tuple[int, int], dict[str, object]] = {}
    for row in map_event_rows:
        map_id = int(row["地图ID"])
        if map_id not in MAP_IDS:
            continue
        event_id = int(row["事件ID"])
        event_metadata[(map_id, event_id)] = {
            "event_id": event_id,
            "event_name": row["事件名"],
            "position": [int(row["X"]), int(row["Y"])],
            "pages": [],
        }

    page_metadata: dict[tuple[int, int, int], dict[str, object]] = {}
    for row in map_page_rows:
        map_id = int(row["地图ID"])
        if map_id not in MAP_IDS:
            continue
        event_id = int(row["事件ID"])
        page = int(row["页面"])
        where = f"Map{map_id}:event{event_id}:page{page}"
        page_metadata[(map_id, event_id, page)] = {
            "page": page,
            "trigger": int(row["触发方式"]),
            "conditions": parse_page_conditions(row["出现条件"], where),
            "graphic": json.loads(row.get("角色图像", "{}") or "{}"),
            "movement_type": int(row.get("移动类型", 0) or 0),
            "movement_speed": int(row.get("移动速度", 3) or 3),
            "movement_frequency": int(row.get("移动频度", 3) or 3),
            "through": str(row.get("穿透", "False")).lower() == "true",
            "always_on_top": str(row.get("常时置顶", "False")).lower() == "true",
            "commands": [],
        }

    maps_output: dict[str, list[dict[str, object]]] = {}
    for command in map_commands:
        event_key = (
            int(command["source_map_id"]),
            int(command["source_id_event"]),
        )
        page_key = (*event_key, int(command["page"]))
        page_entry = page_metadata.get(page_key)
        if page_entry is None:
            raise ValueError(f"Missing event page metadata at {page_key}")
        page_entry["commands"].append({
            "source_index": command["source_index"],
            "indent": command["indent"],
            "code": command["code"],
            "command_type": command["command_type"],
            "params": command["params"],
            "source_text": command["source_text"],
        })

    for (map_id, event_id, page), page_entry in sorted(page_metadata.items()):
        event_key = str(map_id)
        maps_output.setdefault(event_key, [])
        event_entry = event_metadata.get((map_id, event_id))
        if event_entry is None:
            raise ValueError(f"Missing event metadata at Map{map_id}:event{event_id}")
        event_entry["pages"].append(page_entry)
        event_entry["appearance"] = appearance_by_event.get((map_id, event_id), {})
    for (map_id, event_id), event_entry in sorted(event_metadata.items()):
        maps_output.setdefault(str(map_id), []).append(event_entry)
    for events in maps_output.values():
        events.sort(key=lambda event: int(event["event_id"]))
        for event in events:
            event["pages"].sort(key=lambda page: int(page["page"]))
            for page in event["pages"]:
                page["commands"].sort(key=lambda command: int(command["source_index"]))
    map_payload["maps"] = maps_output

    common_output: dict[str, object] = {}
    for common_id in sorted(reachable):
        common = all_common_events[common_id]
        commands = [
            {
                "source_index": command["source_index"],
                "indent": command["indent"],
                "code": command["code"],
                "command_type": command["command_type"],
                "params": command["params"],
                "source_text": command["source_text"],
            }
            for command in common_commands if command["source_id"] == common_id
        ]
        common_output[str(common_id)] = {
            "common_event_id": common_id,
            "name": str(common.get("@name", "")),
            "trigger": int(common.get("@trigger", 0)),
            "switch_id": int(common.get("@switch_id", 0)),
            "commands": commands,
        }
    map_payload["common_events"] = common_output

    combined_counts = Counter()
    for counts in all_command_counts.values():
        combined_counts.update(counts)
    page_condition_dependencies: dict[str, set[int | str]] = {
        "switches": set(),
        "variables": set(),
        "self_switches": set(),
    }
    for page in page_metadata.values():
        conditions = page["conditions"]
        if conditions["switch1_valid"]:
            page_condition_dependencies["switches"].add(int(conditions["switch1_id"]))
        if conditions["switch2_valid"]:
            page_condition_dependencies["switches"].add(int(conditions["switch2_id"]))
        if conditions["variable_valid"]:
            page_condition_dependencies["variables"].add(int(conditions["variable_id"]))
        if conditions["self_switch_valid"]:
            page_condition_dependencies["self_switches"].add(str(conditions["self_switch_ch"]))

    report = {
        "map_ids": list(MAP_IDS),
        "map_event_command_count": len(map_commands),
        "direct_common_event_ids": sorted(direct_calls),
        "reachable_common_event_ids": sorted(reachable),
        "reachable_common_event_command_count": len(common_commands),
        "combined_command_count": sum(combined_counts.values()),
        "combined_command_counts": {
            str(code): count for code, count in sorted(combined_counts.items())
        },
        "missing_common_event_ids": sorted(missing_common_ids),
        "dependencies": {
            name: sorted(values) for name, values in sorted(report_dependencies.items())
        },
        "page_condition_dependencies": {
            name: sorted(values) for name, values in page_condition_dependencies.items()
        },
        "script_strings": script_strings,
        "coverage": coverage_rows,
        "command_counts_by_scope": {
            scope: {str(code): count for code, count in sorted(counts.items())}
            for scope, counts in all_command_counts.items()
        },
    }

    out_dir = PROJECT / "reports"
    out_dir.mkdir(parents=True, exist_ok=True)
    csv_path = out_dir / "rmxp_event_command_coverage.csv"
    with csv_path.open("w", encoding="utf-8-sig", newline="") as stream:
        fields = list(coverage_rows[0].keys()) if coverage_rows else [
            "scope", "code", "command_type", "occurrences"
        ]
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(coverage_rows)
    json_path = out_dir / "rmxp_event_command_coverage.json"
    json_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    slice_path = PROJECT / "data" / "rmxp_event_slice.json"
    slice_path.write_text(json.dumps(map_payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    markdown = [
        f"# RMXP 地图 {', '.join(map(str, MAP_IDS))} 事件指令覆盖",
        "",
        f'- 地图事件命令：**{len(map_commands)}** 条。',
        f'- 直接调用公共事件：**{", ".join(map(str, sorted(direct_calls)))}**。',
        f'- 递归可达公共事件：**{len(reachable)}** 个（ID：{", ".join(map(str, sorted(reachable)))}），共 **{len(common_commands)}** 条命令。',
        f'- 地图事件与可达公共事件命令合计：**{sum(combined_counts.values())}** 条。',
        f'- 脚本/脚本续行字符串（355/655）：**{len(script_strings)}** 条；仅报告原文，不作为 Ruby 执行。',
        f'- 缺失公共事件引用：**{len(missing_common_ids)}** 个。',
        "",
        "## 指令覆盖",
        "",
        "| 范围 | 指令码 | 类型 | 次数 | 来源事件页 | 覆盖状态 | 脚本字符串 | 开关 | 变量 | 公共事件 | 固定地图 | 地图变量 | 动态传送变量 | 物品/武器/防具 ID |",
        "|---|---:|---|---:|---|---|---|---|---|---|---|---|---|---|",
    ]
    for row in coverage_rows:
        item_ids = sorted(set(row["item_ids"]) | set(row["weapon_ids"]) | set(row["armor_ids"]))
        markdown.append(
            f'| {row["scope"]} | {row["code"]} | {row["command_type"]} | '
            f'{row["occurrences"]} | {row["source_event_pages"]} | '
            f'{row["implementation_status"]} | '
            f'{"是" if row["has_script_string"] else "否"} | '
            f'{", ".join(map(str, row["switch_ids"]))} | '
            f'{", ".join(map(str, row["variable_ids"]))} | '
            f'{", ".join(map(str, row["common_event_ids"]))} | '
            f'{", ".join(map(str, row["fixed_map_ids"]))} | '
            f'{", ".join(map(str, row["map_id_variable_ids"]))} | '
            f'{", ".join(map(str, row["transfer_variable_ids"]))} | '
            f'{", ".join(map(str, item_ids))} |'
        )
    markdown.extend([
        "",
        "覆盖状态中的 `logged_safe_skip` 表示保留来源位置并记录后跳过；Ruby 脚本和未知命令绝不求值。条件分歧支持开关、变量和独立开关；循环由步数上限保护，等待/输入由会话恢复。",
        "",
        "## 依赖汇总",
        "",
        f'- 指令引用开关 ID：{", ".join(map(str, sorted(report_dependencies.get("switches", set()))))}',
        f'- 指令引用变量 ID：{", ".join(map(str, sorted(report_dependencies.get("variables", set()))))}',
        f'- 指令引用独立开关索引：{", ".join(map(str, sorted(report_dependencies.get("self_switches", set()))))}',
        f'- 事件页条件开关 ID：{", ".join(map(str, sorted(page_condition_dependencies["switches"])))}',
        f'- 事件页条件变量 ID：{", ".join(map(str, sorted(page_condition_dependencies["variables"])))}',
        f'- 事件页条件独立开关：{", ".join(sorted(page_condition_dependencies["self_switches"]))}',
        f'- 公共事件：{", ".join(map(str, sorted(reachable)))}',
        f'- 固定地图目标：{", ".join(map(str, sorted(report_dependencies.get("map_ids", set()))))}',
        f'- 传送地图 ID 变量：{", ".join(map(str, sorted(report_dependencies.get("map_id_variables", set()))))}',
        f'- 动态传送地图/X/Y 变量：{", ".join(map(str, sorted(report_dependencies.get("transfer_variables", set()))))}',
        "",
        "## 脚本字符串",
        "",
        "以下代码 355/655 原文仅作为审计材料保存；运行器不会 eval 或猜测其效果。",
        "",
    ])
    for script in script_strings:
        source = (
            f'Map{script["source_map_id"]}/event{script["event_id"]}/'
            f'page{script["page"]}/index{script["source_index"]}'
            if script["scope"] == "map_event"
            else f'CommonEvent{script["common_event_id"]}/index{script["source_index"]}'
        )
        text = str(script["text"]).replace("`", "\\`").replace("\n", " ")
        markdown.append(f'- `{source}`：`{text}`')
    markdown.extend([
        "",
        "## 输出",
        "",
        "- `data/rmxp_event_slice.json`：保留地图/事件/页面/公共事件 ID、事件坐标、页面触发方式和条件，以及原始指令序号、缩进、参数及脚本文本的运行器输入。",
        "- `reports/rmxp_event_command_coverage.csv`：按范围和指令码聚合的覆盖表与依赖 ID。",
        "- `reports/rmxp_event_command_coverage.json`：机器可读覆盖报告、依赖汇总和脚本字符串定位。",
    ])
    markdown_path = out_dir / "rmxp_event_command_coverage.md"
    markdown_path.write_text("\n".join(markdown) + "\n", encoding="utf-8")
    print(json.dumps({
        "map_event_commands": len(map_commands),
        "direct_common_events": sorted(direct_calls),
        "reachable_common_events": sorted(reachable),
        "common_event_commands": len(common_commands),
        "script_strings": len(script_strings),
        "missing_common_events": sorted(missing_common_ids),
        "report": str(markdown_path.relative_to(ROOT)),
        "event_data": str(slice_path.relative_to(ROOT)),
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
