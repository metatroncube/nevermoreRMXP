#!/usr/bin/env python3
"""Export the remaining RMXP databases without modifying source data."""
from __future__ import annotations

import gzip
import hashlib
import json
import re
import struct
import zlib
from collections import Counter
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
OUT = ROOT / "数据库完整导出"
DATABASES = (
    "Actors", "Classes", "Items", "Weapons", "Armors", "States",
    "Troops", "CommonEvents", "System",
)
CHALLENGES = tuple(f"Challenge{i}" for i in range(1, 9))
CHALLENGE_COMPONENTS = (
    "description", "characters", "frame_count", "crcs", "compressed_strings",
)
CHALLENGE_STRING_NAMES = (
    "game_system", "game_variables", "game_self_switches", "game_switches",
    "game_troop", "game_map", "game_player", "game_screen", "game_actors",
    "game_party", "floor_enemies", "floor_enemy_damage", "moved_events", "new_map",
)
KNOWN_CLASSES = {
    "RPG::Actor", "RPG::Class", "RPG::Class::Learning", "RPG::Item",
    "RPG::Weapon", "RPG::Armor", "RPG::State", "RPG::Troop",
    "RPG::Troop::Member", "RPG::Troop::Page", "RPG::Troop::Page::Condition",
    "RPG::CommonEvent", "RPG::System", "RPG::System::Words",
    "RPG::System::TestBattler", "RPG::AudioFile", "RPG::EventCommand",
    "RPG::Event", "RPG::Event::Page", "RPG::Event::Page::Condition",
    "RPG::Event::Page::Graphic", "RPG::MoveRoute", "RPG::MoveCommand",
    "Table", "Color", "Tone", "Rect", "Window",
}


class MarshalReader:
    """Ruby Marshal 4.8 reader that keeps non-UTF-8 strings byte-for-byte."""

    def __init__(self, data: bytes):
        if data[:2] != b"\x04\x08":
            raise ValueError(f"Not a Ruby Marshal 4.8 stream at offset 0: {data[:8].hex()}")
        self.data = data
        self.pos = 2
        self.symbols: list[str] = []
        self.objects: list[Any] = []
        self.typed_objects: list[dict[str, Any]] = []

    def byte(self) -> int:
        if self.pos >= len(self.data):
            raise ValueError(f"Unexpected end of Marshal stream at offset {self.pos}")
        value = self.data[self.pos]
        self.pos += 1
        return value

    def bytes(self, count: int) -> bytes:
        if count < 0:
            raise ValueError(f"Negative byte count {count} at offset {self.pos}")
        value = self.data[self.pos:self.pos + count]
        if len(value) != count:
            raise ValueError(
                f"Unexpected end of Marshal stream at offset {self.pos}; "
                f"wanted {count} bytes, got {len(value)}"
            )
        self.pos += count
        return value

    def fixnum(self) -> int:
        n = struct.unpack("b", self.bytes(1))[0]
        if n == 0:
            return 0
        if n > 4:
            return n - 5
        if n < -4:
            return n + 5
        if n > 0:
            return int.from_bytes(self.bytes(n), "little", signed=False)
        n = -n
        return int.from_bytes(self.bytes(n), "little", signed=True)

    def symbol(self) -> str:
        offset = self.pos
        tag = chr(self.byte())
        if tag == ":":
            value = self.bytes(self.fixnum()).decode("utf-8", "replace")
            self.symbols.append(value)
            return value
        if tag == ";":
            index = self.fixnum()
            try:
                return self.symbols[index]
            except IndexError as exc:
                raise ValueError(f"Invalid symbol reference {index} at offset {offset}") from exc
        raise ValueError(f"Expected symbol, got {tag!r} at offset {offset}")

    def _record_typed_object(self, klass: str, tag: str, offset: int) -> None:
        self.typed_objects.append({
            "class": klass,
            "tag": tag,
            "offset": offset,
            "object_index": len(self.objects) - 1,
        })

    def read(self) -> Any:
        offset = self.pos
        tag = chr(self.byte())
        if tag == "0":
            return None
        if tag == "T":
            return True
        if tag == "F":
            return False
        if tag == "i":
            return self.fixnum()
        if tag == ":":
            value = self.bytes(self.fixnum()).decode("utf-8", "replace")
            self.symbols.append(value)
            return {"__symbol__": value}
        if tag == ";":
            index = self.fixnum()
            try:
                return {"__symbol__": self.symbols[index]}
            except IndexError as exc:
                raise ValueError(f"Invalid symbol reference {index} at offset {offset}") from exc
        if tag == "@":
            index = self.fixnum()
            try:
                return self.objects[index]
            except IndexError as exc:
                raise ValueError(f"Invalid object reference {index} at offset {offset}") from exc
        if tag == "[":
            result: list[Any] = []
            self.objects.append(result)
            result.extend(self.read() for _ in range(self.fixnum()))
            return result
        if tag == "{":
            result: dict[str, Any] = {"__hash__": []}
            self.objects.append(result)
            result["__hash__"] = [
                (self.read(), self.read()) for _ in range(self.fixnum())
            ]
            return result
        if tag == '"':
            raw = self.bytes(self.fixnum())
            try:
                result: Any = raw.decode("utf-8")
            except UnicodeDecodeError:
                result = {"__binary_string_hex__": raw.hex()}
            self.objects.append(result)
            return result
        if tag == "I":
            value = self.read()
            ivars = {self.symbol(): self.read() for _ in range(self.fixnum())}
            if isinstance(value, str):
                return {"__string__": value, "__ivars__": ivars}
            if isinstance(value, dict):
                value.setdefault("__ivars__", {}).update(ivars)
            return value
        if tag == "o":
            klass = self.symbol()
            result: dict[str, Any] = {"__class__": klass}
            self.objects.append(result)
            self._record_typed_object(klass, tag, offset)
            for _ in range(self.fixnum()):
                key = self.symbol()
                result[key] = self.read()
            return result
        if tag == "U":
            klass = self.symbol()
            result = {"__class__": klass, "__user_marshaled__": None}
            self.objects.append(result)
            self._record_typed_object(klass, tag, offset)
            result["__user_marshaled__"] = self.read()
            return result
        if tag == "u":
            klass = self.symbol()
            raw = self.bytes(self.fixnum())
            result = {"__class__": klass, "__user_data_hex__": raw.hex()}
            self.objects.append(result)
            self._record_typed_object(klass, tag, offset)
            return result
        if tag == "f":
            try:
                raw = self.bytes(self.fixnum())
                text, separator, tail = raw.partition(b"\x00")
                result = float(text.decode("ascii"))
                if separator and tail:
                    result = {
                        "__float__": result,
                        "__marshal_float_tail_hex__": tail.hex(),
                    }
            except (UnicodeDecodeError, ValueError) as exc:
                raise ValueError(f"Invalid float at offset {offset}: {exc}") from exc
            self.objects.append(result)
            return result
        if tag == "l":
            sign = chr(self.byte())
            count = self.fixnum()
            result = int.from_bytes(self.bytes(count * 2), "little")
            result = result if sign == "+" else -result
            self.objects.append(result)
            return result
        if tag == "S":
            klass = self.symbol()
            result = {"__struct__": klass}
            self.objects.append(result)
            self._record_typed_object(klass, tag, offset)
            for _ in range(self.fixnum()):
                key = self.symbol()
                result[key] = self.read()
            return result
        raise ValueError(
            f"Unsupported Marshal tag {tag!r} at offset {offset}; "
            f"context={self.data[max(0, offset - 8):offset + 16].hex()}"
        )


def json_safe(value: Any, active: dict[int, str] | None = None, path: str = "$") -> Any:
    if active is None:
        active = {}
    if isinstance(value, (dict, list, tuple)):
        identity = id(value)
        if identity in active:
            return {"__cycle_ref__": active[identity]}
        active[identity] = path
        if isinstance(value, dict):
            result = {
                str(key): json_safe(item, active, f"{path}.{key}")
                for key, item in value.items()
            }
        else:
            result = [
                json_safe(item, active, f"{path}[{index}]")
                for index, item in enumerate(value)
            ]
        del active[identity]
        return result
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    return {"__unhandled_python_type__": type(value).__name__, "__repr__": repr(value)}


def write_json(path: Path, value: Any) -> None:
    path.write_text(
        json.dumps(json_safe(value), ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def parse_marshal(data: bytes, source: str, component: str = "") -> tuple[list[Any], list[dict[str, Any]], list[dict[str, Any]]]:
    roots: list[Any] = []
    typed: list[dict[str, Any]] = []
    errors: list[dict[str, Any]] = []
    offset = 0
    while offset < len(data):
        reader: MarshalReader | None = None
        try:
            reader = MarshalReader(data[offset:])
            root = reader.read()
            consumed = reader.pos
            if consumed <= 2:
                raise ValueError(f"Parser made no progress at offset {offset}")
            roots.append(root)
            for entry in reader.typed_objects:
                entry["source"] = source
                entry["component"] = component
                entry["offset"] += offset
                entry["value"] = reader.objects[entry["object_index"]]
                typed.append(entry)
            offset += consumed
        except Exception as exc:
            local_pos = reader.pos if reader is not None else 0
            errors.append({
                "source": source,
                "component": component,
                "offset": offset + local_pos,
                "error_type": type(exc).__name__,
                "message": str(exc),
                "context_hex": data[max(0, offset + local_pos - 8):offset + local_pos + 16].hex(),
                "unparsed_byte_count": len(data) - offset - local_pos,
                "unparsed_tail_hex": data[offset + local_pos:].hex(),
            })
            break
    return roots, typed, errors


def parse_single_file(path: Path) -> tuple[Any, list[dict[str, Any]], list[dict[str, Any]]]:
    raw = path.read_bytes()
    roots, typed, errors = parse_marshal(raw, path.name)
    if len(roots) != 1 and not errors:
        errors.append({
            "source": path.name, "component": "", "offset": len(raw),
            "error_type": "RootCountError",
            "message": f"Expected one Marshal root, parsed {len(roots)}",
            "context_hex": raw[-16:].hex(),
        })
    if roots:
        return roots[0] if len(roots) == 1 else roots, typed, errors
    return None, typed, errors


def walk_paths(value: Any, path: str = "$", seen: set[int] | None = None) -> dict[int, str]:
    if seen is None:
        seen = set()
    result: dict[int, str] = {}
    if not isinstance(value, (dict, list, tuple)) or id(value) in seen:
        return result
    seen.add(id(value))
    result[id(value)] = path
    if isinstance(value, dict):
        for key, item in value.items():
            result.update(walk_paths(item, f"{path}.{key}", seen))
    else:
        for index, item in enumerate(value):
            result.update(walk_paths(item, f"{path}[{index}]", seen))
    return result


def class_summary(value: Any) -> tuple[list[dict[str, Any]], dict[str, int]]:
    fields: Counter[str] = Counter()
    class_counts: Counter[str] = Counter()
    seen: set[int] = set()

    def visit(item: Any) -> None:
        if not isinstance(item, (dict, list, tuple)) or id(item) in seen:
            return
        seen.add(id(item))
        if isinstance(item, dict):
            if "__class__" in item:
                class_counts[str(item["__class__"])] += 1
            fields.update(key for key in item if not key.startswith("__"))
            for child in item.values():
                visit(child)
        else:
            for child in item:
                visit(child)

    visit(value)
    overview = [{"field": field, "record_occurrences": fields[field]} for field in sorted(fields)]
    return overview, dict(sorted(class_counts.items()))


def indexed_export(source: str, value: Any) -> tuple[dict[str, Any], int, int]:
    if not isinstance(value, list):
        return {
            "source_file": source, "storage": "non_array_root",
            "root": value, "record_count": 1 if value is not None else 0,
        }, 1 if value is not None else 0, 0
    records = [{"id": index, "value": record} for index, record in enumerate(value)]
    count = sum(record is not None for record in value)
    return {
        "source_file": source, "storage": "indexed_array",
        "indexed_slots": len(value), "record_count": count, "records": records,
    }, count, len(value)


def challenge_export(path: Path) -> tuple[dict[str, Any], list[dict[str, Any]], list[dict[str, Any]]]:
    source = path.name
    errors: list[dict[str, Any]] = []
    typed: list[dict[str, Any]] = []
    try:
        decompressed = gzip.decompress(path.read_bytes())
    except Exception as exc:
        errors.append({
            "source": source, "component": "gzip", "offset": 0,
            "error_type": type(exc).__name__, "message": str(exc), "context_hex": "",
        })
        return {"source_file": source, "storage": "gzip_marshaled_streams", "roots": []}, typed, errors
    roots, typed, parse_errors = parse_marshal(decompressed, source)
    errors.extend(parse_errors)
    components: list[dict[str, Any]] = []
    for index, value in enumerate(roots):
        name = CHALLENGE_COMPONENTS[index] if index < len(CHALLENGE_COMPONENTS) else f"root_{index}"
        components.append({"index": index, "name": name, "value": value})

    nested: list[dict[str, Any]] = []
    if len(roots) > 4 and isinstance(roots[4], list):
        for index, encoded in enumerate(roots[4]):
            name = CHALLENGE_STRING_NAMES[index] if index < len(CHALLENGE_STRING_NAMES) else f"string_{index}"
            entry: dict[str, Any] = {"index": index, "name": name}
            if isinstance(encoded, dict) and "__binary_string_hex__" in encoded:
                compressed = bytes.fromhex(encoded["__binary_string_hex__"])
            elif isinstance(encoded, dict) and "__string__" in encoded:
                text = encoded["__string__"]
                compressed = text.encode("utf-8") if isinstance(text, str) else b""
            elif isinstance(encoded, str):
                compressed = encoded.encode("utf-8")
            else:
                compressed = b""
                errors.append({
                    "source": source, "component": f"compressed_strings[{index}]",
                    "offset": -1, "error_type": "UnexpectedStringType",
                    "message": f"Cannot decode nested compressed string from {type(encoded).__name__}",
                    "context_hex": "",
                })
            entry["compressed_byte_count"] = len(compressed)
            entry["compressed_sha256"] = hashlib.sha256(compressed).hexdigest()
            try:
                inflated = zlib.decompress(compressed)
                inner_roots, inner_typed, inner_errors = parse_marshal(
                    inflated, source, f"{name}[{index}]",
                )
                typed.extend(inner_typed)
                errors.extend(inner_errors)
                entry["inflated_byte_count"] = len(inflated)
                entry["roots"] = inner_roots
                if len(inner_roots) == 1:
                    entry["value"] = inner_roots[0]
            except Exception as exc:
                errors.append({
                    "source": source, "component": f"{name}[{index}]",
                    "offset": -1, "error_type": type(exc).__name__,
                    "message": f"Nested zlib/Marshal decode failed: {exc}",
                    "context_hex": compressed[:16].hex(),
                })
                entry["compressed_payload_hex"] = compressed.hex()
            nested.append(entry)
    return {
        "source_file": source, "storage": "gzip_marshaled_streams",
        "decompressed_byte_count": len(decompressed),
        "components": components, "nested_marshaled_payloads": nested,
    }, typed, errors


def append_reference(
    findings: list[dict[str, Any]], source: str, path: str, target: str,
    value: Any, valid_ids: set[int],
) -> None:
    if value is None or value == 0:
        return
    if isinstance(value, bool) or not isinstance(value, int):
        findings.append({
            "source": source, "path": path, "target_database": target,
            "referenced_id": value, "status": "invalid_reference_type",
        })
    elif value not in valid_ids:
        findings.append({
            "source": source, "path": path, "target_database": target,
            "referenced_id": value, "status": "missing_target_id",
        })


def add_list_references(
    findings: list[dict[str, Any]], source: str, path: str, target: str,
    values: Any, valid_ids: set[int],
) -> None:
    if not isinstance(values, list):
        if values not in (None, 0):
            append_reference(findings, source, path, target, values, valid_ids)
        return
    for index, value in enumerate(values):
        append_reference(findings, source, f"{path}[{index}]", target, value, valid_ids)


def discover_references(
    database_values: dict[str, Any], challenge_values: dict[str, Any],
) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    target_ids: dict[str, set[int]] = {}
    for name in DATABASES:
        value = database_values.get(name)
        if isinstance(value, list):
            target_ids[name] = {
                index for index, record in enumerate(value)
                if index > 0 and record is not None
            }
    for name in ("Enemies", "Skills", "MapInfos"):
        path = DATA / f"{name}.rxdata"
        if path.exists():
            root, _, _ = parse_single_file(path)
            if isinstance(root, list):
                target_ids[name] = {
                    index for index, record in enumerate(root)
                    if index > 0 and record is not None
                }
    target_ids["MapInfos"] = target_ids.get("MapInfos", set())
    target_ids["MapInfos"].update(
        int(match.group(1))
        for path in DATA.glob("Map*.rxdata")
        if (match := re.fullmatch(r"Map(\d+)\.rxdata", path.name))
    )
    system = database_values.get("System")
    if isinstance(system, dict) and isinstance(system.get("@elements"), list):
        target_ids["Elements"] = set(range(1, len(system["@elements"])))

    for name in DATABASES:
        value = database_values.get(name)
        if not isinstance(value, list):
            continue
        for record_id, record in enumerate(value):
            if not isinstance(record, dict):
                continue
            base = f"{name}[{record_id}]"
            if name == "Actors":
                append_reference(findings, name, f"{base}.@class_id", "Classes",
                                 record.get("@class_id"), target_ids.get("Classes", set()))
                append_reference(findings, name, f"{base}.@weapon_id", "Weapons",
                                 record.get("@weapon_id"), target_ids.get("Weapons", set()))
                for slot in range(1, 5):
                    append_reference(findings, name, f"{base}.@armor{slot}_id", "Armors",
                                     record.get(f"@armor{slot}_id"), target_ids.get("Armors", set()))
            elif name == "Classes":
                add_list_references(findings, name, f"{base}.@weapon_set", "Weapons",
                                    record.get("@weapon_set"), target_ids.get("Weapons", set()))
                add_list_references(findings, name, f"{base}.@armor_set", "Armors",
                                    record.get("@armor_set"), target_ids.get("Armors", set()))
                learnings = record.get("@learnings", [])
                for learn_index, learning in enumerate(learnings if isinstance(learnings, list) else []):
                    if isinstance(learning, dict):
                        append_reference(findings, name, f"{base}.@learnings[{learn_index}].@skill_id",
                                         "Skills", learning.get("@skill_id"), target_ids.get("Skills", set()))
            elif name in ("Items", "Weapons", "Armors"):
                add_list_references(findings, name, f"{base}.@plus_state_set", "States",
                                    record.get("@plus_state_set"), target_ids.get("States", set()))
                add_list_references(findings, name, f"{base}.@minus_state_set", "States",
                                    record.get("@minus_state_set"), target_ids.get("States", set()))
                add_list_references(findings, name, f"{base}.@element_set", "Elements",
                                    record.get("@element_set"), target_ids.get("Elements", set()))
                if name == "Items":
                    append_reference(findings, name, f"{base}.@common_event_id", "CommonEvents",
                                     record.get("@common_event_id"), target_ids.get("CommonEvents", set()))
                if name == "Armors":
                    append_reference(findings, name, f"{base}.@auto_state_id", "States",
                                     record.get("@auto_state_id"), target_ids.get("States", set()))
                    add_list_references(findings, name, f"{base}.@guard_state_set", "States",
                                        record.get("@guard_state_set"), target_ids.get("States", set()))
                    add_list_references(findings, name, f"{base}.@guard_element_set", "Elements",
                                        record.get("@guard_element_set"), target_ids.get("Elements", set()))
            elif name == "States":
                add_list_references(findings, name, f"{base}.@plus_state_set", "States",
                                    record.get("@plus_state_set"), target_ids.get("States", set()))
                add_list_references(findings, name, f"{base}.@minus_state_set", "States",
                                    record.get("@minus_state_set"), target_ids.get("States", set()))
            elif name == "Troops":
                members = record.get("@members", [])
                for member_index, member in enumerate(members if isinstance(members, list) else []):
                    if isinstance(member, dict):
                        append_reference(findings, name, f"{base}.@members[{member_index}].@enemy_id",
                                         "Enemies", member.get("@enemy_id"), target_ids.get("Enemies", set()))
                pages = record.get("@pages", [])
                for page_index, page in enumerate(pages if isinstance(pages, list) else []):
                    if isinstance(page, dict):
                        scan_event_commands(
                            findings, name, f"{base}.@pages[{page_index}].@list",
                            page.get("@list"), target_ids,
                        )
            elif name == "CommonEvents":
                commands = record.get("@list", [])
                scan_event_commands(findings, name, f"{base}.@list", commands, target_ids)
        if name == "System":
            break

    system = database_values.get("System")
    if isinstance(system, dict):
        for field in ("@start_map_id", "@edit_map_id"):
            append_reference(findings, "System", f"$.{field}", "MapInfos",
                             system.get(field), target_ids.get("MapInfos", set()))
        append_reference(findings, "System", "$.@test_troop_id", "Troops",
                         system.get("@test_troop_id"), target_ids.get("Troops", set()))
        add_list_references(findings, "System", "$.@party_members", "Actors",
                            system.get("@party_members"), target_ids.get("Actors", set()))
        for index, battler in enumerate(system.get("@test_battlers", []) or []):
            if isinstance(battler, dict):
                append_reference(findings, "System", f"$.@test_battlers[{index}].@actor_id",
                                 "Actors", battler.get("@actor_id"), target_ids.get("Actors", set()))

    for name, exported in challenge_values.items():
        roots = exported.get("components", []) if isinstance(exported, dict) else []
        for component in roots:
            if component.get("name") != "compressed_strings":
                continue
            for payload in exported.get("nested_marshaled_payloads", []):
                values = payload.get("roots", [])
                for root_index, root in enumerate(values):
                    scan_known_id_fields(
                        findings, f"{name}.{payload.get('name')}[{payload.get('index')}].root[{root_index}]",
                        root, target_ids,
                    )
    return findings


def scan_event_commands(
    findings: list[dict[str, Any]], source: str, base: str, commands: Any,
    target_ids: dict[str, set[int]],
) -> None:
    if not isinstance(commands, list):
        return
    command_targets = {
        117: "CommonEvents", 126: "Items", 127: "Weapons", 128: "Armors",
    }
    for index, command in enumerate(commands):
        if not isinstance(command, dict):
            continue
        code = command.get("@code")
        params = command.get("@parameters", [])
        target = command_targets.get(code)
        if target and isinstance(params, list) and params:
            append_reference(findings, source, f"{base}[{index}].@parameters[0]", target,
                             params[0], target_ids.get(target, set()))


def scan_known_id_fields(
    findings: list[dict[str, Any]], path: str, value: Any,
    target_ids: dict[str, set[int]], seen: set[int] | None = None,
) -> None:
    if seen is None:
        seen = set()
    field_targets = {
        "@actor_id": "Actors", "@class_id": "Classes", "@weapon_id": "Weapons",
        "@armor1_id": "Armors", "@armor2_id": "Armors", "@armor3_id": "Armors",
        "@armor4_id": "Armors", "@item_id": "Items", "@state_id": "States",
        "@troop_id": "Troops", "@map_id": "MapInfos", "@common_event_id": "CommonEvents",
    }
    if isinstance(value, dict):
        if id(value) in seen:
            return
        seen.add(id(value))
        for key, child in value.items():
            if key in field_targets:
                append_reference(findings, "Challenge", f"{path}.{key}", field_targets[key],
                                 child, target_ids.get(field_targets[key], set()))
            scan_known_id_fields(findings, f"{path}.{key}", child, target_ids, seen)
    elif isinstance(value, (list, tuple)):
        if id(value) in seen:
            return
        seen.add(id(value))
        for index, child in enumerate(value):
            scan_known_id_fields(findings, f"{path}[{index}]", child, target_ids, seen)


def csv_write(path: Path, fieldnames: list[str], rows: list[dict[str, Any]]) -> None:
    import csv

    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=fieldnames, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise FileExistsError(
            f"Refusing to overwrite non-empty export directory: {OUT}"
        )
    OUT.mkdir(exist_ok=True)
    parse_errors: list[dict[str, Any]] = []
    unknown_objects: list[dict[str, Any]] = []
    database_values: dict[str, Any] = {}
    challenge_values: dict[str, Any] = {}
    file_summaries: list[dict[str, Any]] = []
    field_rows: list[dict[str, Any]] = []

    for name in DATABASES:
        path = DATA / f"{name}.rxdata"
        if not path.is_file():
            parse_errors.append({
                "source": path.name, "component": "", "offset": 0,
                "error_type": "MissingSourceFile", "message": "Source file not found",
                "context_hex": "",
            })
            continue
        value, typed, errors = parse_single_file(path)
        database_values[name] = value
        parse_errors.extend(errors)
        paths = walk_paths(value)
        for entry in typed:
            object_value = entry.pop("value")
            object_path = paths.get(id(object_value))
            if entry["class"] not in KNOWN_CLASSES:
                row = {
                    "source": path.name, "component": entry["component"],
                    "class_or_type": entry["class"], "marshal_tag": entry["tag"],
                    "offset": entry["offset"],
                    "object_path": object_path or "(unreachable from parsed root)",
                    "status": "unknown_class_structure_preserved",
                }
                if object_path is None:
                    row["status"] = "unknown_class_payload_preserved_separately"
                    row["object_payload"] = object_value
                unknown_objects.append(row)
        overview, classes = class_summary(value)
        for field in overview:
            field_rows.append({
                "source": path.name, "field": field["field"],
                "record_occurrences": field["record_occurrences"],
            })
        exported, count, slots = indexed_export(path.name, value)
        write_json(OUT / f"{name}.json", exported)
        file_summaries.append({
            "source": path.name, "record_count": count, "indexed_slots": slots,
            "field_count": len(overview), "fields": overview, "object_classes": classes,
            "parse_errors": len(errors),
        })

    for name in CHALLENGES:
        path = DATA / f"{name}.rxdata"
        if not path.is_file():
            parse_errors.append({
                "source": path.name, "component": "", "offset": 0,
                "error_type": "MissingSourceFile", "message": "Source file not found",
                "context_hex": "",
            })
            continue
        exported, typed, errors = challenge_export(path)
        challenge_values[name] = exported
        parse_errors.extend(errors)
        paths = walk_paths(exported)
        for entry in typed:
            object_value = entry.pop("value")
            object_path = paths.get(id(object_value))
            if entry["class"] not in KNOWN_CLASSES:
                row = {
                    "source": path.name, "component": entry["component"],
                    "class_or_type": entry["class"], "marshal_tag": entry["tag"],
                    "offset": entry["offset"],
                    "object_path": object_path or "(unreachable from parsed root)",
                    "status": "unknown_class_structure_preserved",
                }
                if object_path is None:
                    row["status"] = "unknown_class_payload_preserved_separately"
                    row["object_payload"] = object_value
                unknown_objects.append(row)
        challenge_field_counts: Counter[str] = Counter()
        challenge_class_counts: Counter[str] = Counter()
        for payload in exported.get("nested_marshaled_payloads", []):
            for root_index, root in enumerate(payload.get("roots", [])):
                overview, classes = class_summary(root)
                challenge_field_counts.update({
                    field["field"]: field["record_occurrences"] for field in overview
                })
                challenge_class_counts.update(classes)
                for field in overview:
                    field_rows.append({
                        "source": f"{path.name}:{payload.get('name')}[{root_index}]",
                        "field": field["field"],
                        "record_occurrences": field["record_occurrences"],
                    })
        write_json(OUT / f"{name}.json", exported)
        nested_count = len(exported.get("nested_marshaled_payloads", []))
        total_nested_roots = sum(
            len(item.get("roots", []))
            for item in exported.get("nested_marshaled_payloads", [])
        )
        file_summaries.append({
            "source": path.name,
            "record_count": len(exported.get("components", [])) + total_nested_roots,
            "indexed_slots": "", "field_count": len(challenge_field_counts),
            "fields": [
                {"field": field, "record_occurrences": challenge_field_counts[field]}
                for field in sorted(challenge_field_counts)
            ],
            "object_classes": dict(sorted(challenge_class_counts.items())),
            "top_level_root_count": len(exported.get("components", [])),
            "nested_payload_count": nested_count,
            "nested_root_count": total_nested_roots,
            "parse_errors": len(errors),
        })

    references = discover_references(database_values, challenge_values)
    summary = {
        "source_root": str(DATA),
        "output_root": str(OUT),
        "files_requested": len(DATABASES) + len(CHALLENGES),
        "files_exported": len(file_summaries),
        "total_record_count": sum(row["record_count"] for row in file_summaries),
        "total_indexed_slots": sum(row["indexed_slots"] or 0 for row in file_summaries),
        "parse_error_count": len(parse_errors),
        "unknown_object_count": len(unknown_objects),
        "reference_anomaly_count": len(references),
        "file_summaries": file_summaries,
    }
    write_json(OUT / "导出总览.json", summary)
    write_json(OUT / "解析错误.json", parse_errors)
    write_json(OUT / "未知对象与类型.json", unknown_objects)
    write_json(OUT / "引用异常.json", references)
    csv_write(OUT / "记录数与字段概览.csv", [
        "source", "field", "record_occurrences",
    ], field_rows)
    csv_write(OUT / "解析错误.csv", [
        "source", "component", "offset", "error_type", "message", "context_hex",
    ], parse_errors)
    csv_write(OUT / "未知对象与类型.csv", [
        "source", "component", "class_or_type", "marshal_tag",
        "offset", "object_path", "status",
    ], unknown_objects)
    csv_write(OUT / "引用异常.csv", [
        "source", "path", "target_database", "referenced_id", "status",
    ], references)
    (OUT / "导出说明.md").write_text(
        "# RMXP 剩余数据库只读导出\n\n"
        "导出由 `export_remaining_databases.py` 生成。原始 `.rxdata`、既有导出目录及 `ProjectNeverMore` 均只读；输出 JSON 保留原始数组槽位/ID、全部已解析字段和嵌套结构。字符串上的 Marshal 实例变量、用户数据原始十六进制和无法解码的二进制字符串也会保留。\n\n"
        "`Challenge1–8` 是 gzip 中串接的 Marshal 对象，其压缩字符串会以二进制十六进制保留，并尝试解压和递归解析可识别的内部 Marshal 数据。未知 Marshal 类会连同文件、组件、字节偏移和对象路径列出；无法继续解析的标签/数据记录在解析错误中，不会静默跳过。\n\n"
        "引用异常只检查可明确识别的数据库关系及公共事件调用；不推断任意脚本、变量或字符串里的数字为数据库 ID。目标数据库之外（如技能、敌人、地图信息）的引用通过只读加载对应文件校验。\n",
        encoding="utf-8",
    )
    print(json.dumps({
        key: summary[key]
        for key in (
            "files_requested", "files_exported", "total_record_count",
            "total_indexed_slots", "parse_error_count", "unknown_object_count",
            "reference_anomaly_count",
        )
    } | {
        "files": [
            {
                key: row.get(key, "")
                for key in (
                    "source", "record_count", "indexed_slots",
                    "top_level_root_count", "nested_payload_count",
                    "nested_root_count", "field_count", "parse_errors",
                )
                if key in row
            }
            for row in file_summaries
        ]
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
