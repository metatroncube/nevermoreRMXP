#!/usr/bin/env python3
"""Read the project's Ruby 1.8 Marshal databases and export enemy source data."""
from __future__ import annotations

import csv
import json
import re
import struct
from pathlib import Path


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
OUT = ROOT / "敌人数据导出"


class MarshalReader:
    def __init__(self, data: bytes):
        if data[:2] != b"\x04\x08":
            raise ValueError("Not a Ruby Marshal 4.8 file")
        self.data = data
        self.pos = 2
        self.symbols: list[str] = []
        self.objects: list[object] = []

    def byte(self) -> int:
        v = self.data[self.pos]
        self.pos += 1
        return v

    def bytes(self, n: int) -> bytes:
        v = self.data[self.pos:self.pos+n]
        if len(v) != n:
            raise ValueError("Unexpected end of Marshal stream")
        self.pos += n
        return v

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

    def sym(self) -> str:
        tag = chr(self.byte())
        if tag == ":":
            s = self.bytes(self.fixnum()).decode("utf-8", "replace")
            self.symbols.append(s)
            return s
        if tag == ";":
            return self.symbols[self.fixnum()]
        raise ValueError(f"Expected symbol, got {tag!r} at offset {self.pos-1}; bytes={self.data[self.pos-8:self.pos+16].hex()}")

    def read(self):
        tag = chr(self.byte())
        if tag == "0": return None
        if tag == "T": return True
        if tag == "F": return False
        if tag == "i": return self.fixnum()
        if tag == ":":
            s = self.bytes(self.fixnum()).decode("utf-8", "replace")
            self.symbols.append(s)
            return {"__symbol__": s}
        if tag == ";": return {"__symbol__": self.symbols[self.fixnum()]}
        if tag == "@": return self.objects[self.fixnum()]
        if tag == "[":
            arr = []
            self.objects.append(arr)
            arr.extend(self.read() for _ in range(self.fixnum()))
            return arr
        if tag == "{":
            obj = {"__hash__": []}
            self.objects.append(obj)
            obj["__hash__"] = [(self.read(), self.read()) for _ in range(self.fixnum())]
            return obj
        if tag == '"':
            s = self.bytes(self.fixnum()).decode("utf-8", "replace")
            self.objects.append(s)
            return s
        if tag == "I":
            value = self.read()
            count = self.fixnum()
            ivars = {}
            for _ in range(count):
                key = self.sym()
                ivars[key] = self.read()
            if isinstance(value, str):
                return {"__string__": value, "__ivars__": ivars}
            if isinstance(value, dict):
                value.setdefault("__ivars__", {}).update(ivars)
            return value
        if tag == "o":
            klass = self.sym()
            obj = {"__class__": klass}
            self.objects.append(obj)
            for _ in range(self.fixnum()):
                key = self.sym()
                obj[key] = self.read()
            return obj
        if tag == "U":
            klass = self.sym()
            obj = {"__class__": klass, "__user_marshaled__": None}
            self.objects.append(obj)
            obj["__user_marshaled__"] = self.read()
            return obj
        if tag == "u":
            klass = self.sym()
            raw = self.bytes(self.fixnum())
            obj = {"__class__": klass, "__user_data_hex__": raw.hex()}
            self.objects.append(obj)
            return obj
        if tag == "f":
            s = self.bytes(self.fixnum()).decode("ascii")
            v = float(s)
            self.objects.append(v)
            return v
        if tag == "l":
            sign = chr(self.byte())
            n = self.fixnum()
            v = int.from_bytes(self.bytes(n*2), "little")
            v = v if sign == "+" else -v
            self.objects.append(v)
            return v
        if tag == "S":
            klass = self.sym()
            obj = {"__struct__": klass}
            self.objects.append(obj)
            for _ in range(self.fixnum()):
                key = self.sym()
                obj[key] = self.read()
            return obj
        raise ValueError(f"Unsupported Marshal tag {tag!r} at offset {self.pos-1}")


def load_rx(path: Path):
    return MarshalReader(path.read_bytes()).read()


def val(v):
    if isinstance(v, dict) and "__string__" in v: return v["__string__"]
    if isinstance(v, dict) and "__user_marshaled__" in v: return v["__user_marshaled__"]
    return v


def plain(v):
    if isinstance(v, dict):
        if "__string__" in v: return val(v)
        return {str(k): plain(x) for k, x in v.items()}
    if isinstance(v, list): return [plain(x) for x in v]
    return v


def object_rows(arr):
    return [(i, x) for i, x in enumerate(arr or []) if isinstance(x, dict)]


def csvwrite(path: Path, fields, rows):
    with path.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)


def main():
    OUT.mkdir(exist_ok=True)
    enemies = load_rx(DATA / "Enemies.rxdata")
    skills = load_rx(DATA / "Skills.rxdata")
    einfo = load_rx(DATA / "MapInfos.rxdata")
    enemy_list = dict(object_rows(enemies))
    skill_list = dict(object_rows(skills))
    skill_names = {i: str(val(s.get("@name", ""))) for i, s in skill_list.items()}

    placements = []
    map_names = {}
    for i, mi in object_rows(einfo):
        map_names[i] = str(val(mi.get("@name", "")))
    for p in sorted(DATA.glob("Map*.rxdata")):
        found = re.search(r"^Map(\d+)\.rxdata$", p.name)
        if not found: continue
        mid = int(found.group(1))
        m = load_rx(p)
        events = m.get("@events", {})
        for eid, ev in (events.get("__hash__", []) if isinstance(events, dict) else []):
            evname = str(val(ev.get("@name", "")))
            # EnemyReady recognizes map events whose names begin with 怪物 and takes the rest as DB ID.
            match = re.match(r"^怪物\s*(\d+)", evname)
            if match:
                enemy_id = int(match.group(1))
                placements.append({"地图ID": mid, "地图名": map_names.get(mid, ""), "事件ID": eid,
                                   "事件名原文": evname, "怪物ID": enemy_id,
                                   "怪物名": str(val(enemy_list.get(enemy_id, {}).get("@name", ""))),
                                   "事件图像": str(val(ev.get("@character_name", "")))})

    master, skill_params, uses = [], [], []
    for eid, e in enemy_list.items():
        if eid == 0: continue
        name = str(val(e.get("@name", "")))
        name_parts = name.split(":")
        ranks = e.get("@element_ranks", {})
        table = []
        if isinstance(ranks, dict) and ranks.get("__class__") == "Table":
            raw = bytes.fromhex(ranks.get("__user_data_hex__", ""))
            if len(raw) >= 20:
                # RGSS Table stores 3 dimensions, a data count, then signed 16-bit cells.
                count = struct.unpack_from("<I", raw, 16)[0]
                if 20 + count * 2 == len(raw):
                    table = list(struct.unpack_from("<" + "h" * count, raw, 20))
        active = []
        param_index = 0
        for sid in range(1, len(skill_list)):
            # RGSS element rank 1 is the project convention for an enemy skill/passive.
            if sid >= len(table) or table[sid] != 1: continue
            sk = skill_list.get(sid, {})
            desc = str(val(sk.get("@description", "")))
            scope = sk.get("@scope", "")
            param = ""
            if "\\v" in desc:
                param_index += 1
                param = name_parts[param_index] if param_index < len(name_parts) else ""
            record = {"怪物ID": eid, "怪物名": name_parts[0], "技能ID": sid,
                      "技能名": skill_names.get(sid, ""), "技能范围": scope,
                      "技能说明原文": desc, "数据库标记": 1,
                      "怪物名参数序号": param_index if param else "",
                      "怪物名参数原文": param,
                      "参数状态": "有参数" if param else ("说明含\\v但缺参数" if "\\v" in desc else "无内嵌参数")}
            skill_params.append(record)
            active.append(f"{sid}:{skill_names.get(sid, '')}" + (f" [{param}]" if param else ""))
            uses.append({"怪物ID": eid, "怪物名": name_parts[0], "技能ID": sid,
                         "技能名": skill_names.get(sid, ""), "技能顺序": len(active),
                         "参数原文": param})
        master.append({"怪物ID": eid, "怪物名": name_parts[0], "数据库名原文": name,
                       "冒号字段数": max(0, len(name_parts)-1), "基础生命": e.get("@maxhp"),
                       "基础攻击": e.get("@atk"), "基础防御": e.get("@pdef"),
                       "基础魔防": e.get("@mdef"), "基础等级": e.get("@str"),
                       "基础敏捷": e.get("@agi"), "基础回避": e.get("@eva"),
                       "战斗图": val(e.get("@battler_name", "")),
                       "已配置技能数": len(active), "技能摘要": " | ".join(active),
                       "地图出现次数": sum(1 for x in placements if x["怪物ID"] == eid)})

    # Add an explicitly sourced, straight-line Monster.Load baseline beside raw database values.
    load_by_id = {r["怪物ID"]: r for r in master}
    load_sources = {}
    attr_script = ROOT / "Scripts" / "怪物属性.rb"
    if attr_script.exists():
        for ln, line in enumerate(attr_script.read_text(encoding="utf-8-sig", errors="replace").splitlines(), 1):
            if ln >= 754 or not line.startswith("    set("): continue
            call = re.search(r"\bset\(([^()\n]+)\)", line)
            if not call: continue
            args = [a.strip() for a in call.group(1).split(",")]
            if len(args) < 5 or not args[0].isdigit(): continue
            eid = int(args[0]); row = load_by_id.get(eid)
            if not row: continue
            fields = ["Load后生命", "Load后攻击", "Load后防御", "Load后攻速", "Load后护甲"]
            bases = ["基础生命", "基础攻击", "基础防御", "基础敏捷", "基础回避"]
            values = [args[k] if k < len(args) else ("0" if k == 5 else "") for k in range(1, 6)]
            for col, arg, base_col in zip(fields, values, bases):
                if not arg: continue
                if re.fullmatch(r"-?\d+", arg): row[col] = int(arg)
                elif not row.get(col): row[col] = row[base_col]
            load_sources.setdefault(eid, []).append(str(ln))
    for row in master:
        for col, base_col in [("Load后生命", "基础生命"), ("Load后攻击", "基础攻击"),
                              ("Load后防御", "基础防御"), ("Load后攻速", "基础敏捷"),
                              ("Load后护甲", "基础回避")]:
            row.setdefault(col, row[base_col])
        row["Load固定覆盖行"] = ",".join(load_sources.get(row["怪物ID"], []))

    # Script-level name strings are a second source of colon-delimited parameters.
    script_names = []
    for sp in (ROOT / "Scripts").glob("*.rb"):
        try: lines = sp.read_text(encoding="utf-8-sig", errors="replace").splitlines()
        except OSError: continue
        for ln, line in enumerate(lines, 1):
            match = re.search(r'\$data_enemies\[(\d+)\]\.name\s*=\s*(.+?)(?:\s+#.*)?$', line)
            if not match: continue
            rhs = match.group(2).strip()
            literal = None
            if len(rhs) >= 2 and rhs[0] in "\"'" and rhs[-1] == rhs[0] and "#{" not in rhs:
                literal = rhs[1:-1]
            eid = int(match.group(1))
            base_rows = [r for r in skill_params if r["怪物ID"] == eid]
            parameter_index = 0
            params = {r["技能ID"]: r for r in base_rows}
            parts = literal.split(":") if literal is not None else []
            for row in base_rows:
                has_param = "\\v" in row["技能说明原文"]
                if has_param:
                    parameter_index += 1
                    row["脚本名称参数原文"] = parts[parameter_index] if parameter_index < len(parts) else ""
                    row["脚本参数来源"] = f"{sp.name}:{ln}" if len(parts) > parameter_index else "缺少字段"
            script_names.append({"怪物ID": eid, "脚本": sp.name, "行号": ln,
                                 "名称赋值表达式": rhs, "静态字符串": literal or "",
                                 "参数解析状态": "静态，已展开技能参数" if literal is not None else "动态表达式，需结合运行条件",
                                 "涉及技能数": len(base_rows)})
    names_by_id = {}
    for item in script_names:
        names_by_id.setdefault(item["怪物ID"], []).append(item)
    for row in master:
        matches = names_by_id.get(row["怪物ID"], [])
        row["脚本名称覆盖候选"] = " | ".join(
            (x["静态字符串"].split(":", 1)[0] if x["静态字符串"] else x["名称赋值表达式"])
            for x in matches)
        row["脚本名称来源"] = " | ".join(f"{x['脚本']}:{x['行号']}" for x in matches)

    csvwrite(OUT / "敌人基础属性.csv", list(master[0]), master)
    skill_fields = ["怪物ID", "怪物名", "技能ID", "技能名", "技能范围", "技能说明原文",
                    "数据库标记", "怪物名参数序号", "怪物名参数原文", "参数状态",
                    "脚本名称参数原文", "脚本参数来源"]
    csvwrite(OUT / "敌人技能与参数.csv", skill_fields, skill_params)
    csvwrite(OUT / "脚本内敌人名称与参数.csv",
             ["怪物ID", "脚本", "行号", "名称赋值表达式", "静态字符串", "参数解析状态", "涉及技能数"], script_names)
    csvwrite(OUT / "地图敌人位置.csv", list(placements[0]) if placements else [], placements)
    csvwrite(OUT / "技能被敌人引用.csv", list(uses[0]) if uses else [], uses)

    # Find explicit database mutations and the project's Monster.set bulk override calls.
    override_pattern = re.compile(r"\$data_enemies\[(\d+)\]\.([A-Za-z_]+)\s*(=|\+=|-=|\*=|/=)|\$enemies_skills\[(\d+)\]")
    overrides = []
    stat_overrides = []
    for sp in (ROOT / "Scripts").glob("*.rb"):
        try: lines = sp.read_text(encoding="utf-8-sig", errors="replace").splitlines()
        except OSError: continue
        in_comment = False
        for ln, line in enumerate(lines, 1):
            if "=begin" in line: in_comment = True
            if not in_comment:
                match = override_pattern.search(line)
                if match:
                    overrides.append({"脚本": sp.name, "行号": ln, "代码原文": line.strip(),
                                      "怪物ID": match.group(1) or match.group(4) or "",
                                      "字段": match.group(2) or "技能数组"})
                for call in (re.finditer(r"(?<![.\w])set\(([^()\n]+)\)", line)
                             if sp.name == "怪物属性.rb" else []):
                    args = [a.strip() for a in call.group(1).split(",")]
                    if args and args[0].isdigit():
                        method = "Load" if ln < 754 else "special_set"
                        overrides.append({"脚本": sp.name, "行号": ln, "代码原文": line.strip(),
                                          "怪物ID": args[0], "字段": "Monster.set(hp,atk,pdef,speed,armor,gold,exp)"})
                        stat_overrides.append({"怪物ID": args[0], "脚本": sp.name, "方法": method, "行号": ln,
                                               "生命覆盖": args[1] if len(args) > 1 else "",
                                               "攻击覆盖": args[2] if len(args) > 2 else "",
                                               "防御覆盖": args[3] if len(args) > 3 else "",
                                               "攻速覆盖": args[4] if len(args) > 4 else "",
                                               "护甲覆盖": args[5] if len(args) > 5 else "",
                                               "金币参数": args[6] if len(args) > 6 else "默认不改",
                                               "经验参数": args[7] if len(args) > 7 else "默认不改",
                                               "代码原文": line.strip()})
            if "=end" in line: in_comment = False
    csvwrite(OUT / "脚本显式怪物覆盖.csv", ["脚本", "行号", "代码原文", "怪物ID", "字段"], overrides)
    csvwrite(OUT / "怪物属性脚本覆盖.csv",
             ["怪物ID", "脚本", "方法", "行号", "生命覆盖", "攻击覆盖", "防御覆盖", "攻速覆盖", "护甲覆盖", "金币参数", "经验参数", "代码原文"],
             stat_overrides)

    (OUT / "导出说明.md").write_text(
        "# 敌人数据导出\n\n"
        "本目录数据来自项目 `Data/Enemies.rxdata`、`Data/Skills.rxdata`、地图事件和 `Scripts/*.rb`。\n\n"
        "- `敌人基础属性.csv`：同时保留数据库原始基础值与 `Monster.Load` 中四空格缩进的直线式 `set(...)` 覆盖后值；分支内、条件式和战斗时动态属性仍在覆盖明细中，不冒充通用最终值。\n"
        "- `敌人技能与参数.csv`：按敌人 element_ranks 中标记为 1 的技能展开；技能参数按运行代码使用的敌人名冒号字段顺序提取。\n"
        "- `技能被敌人引用.csv`：适合按技能反查怪物的长表。\n"
        "- `地图敌人位置.csv`：地图事件名 `怪物<ID>` 到数据库敌人 ID 的关联。\n"
        "- `脚本显式怪物覆盖.csv`：扫描到的字面量 ID 数据修改位置，需人工确认运行条件。战斗中按玩家、难度、光环、技能或地图状态计算的动态属性不可能合并成一个通用静态数值。\n\n"
        "- `怪物属性脚本覆盖.csv`：展开 `怪物属性.rb` 中 `Monster.set` 的属性参数；`Load` 和条件式 `special_set` 分开标记，不能不看条件就直接覆盖基础值。\n"
        "- `脚本内敌人名称与参数.csv`：提取脚本对敌人名称的赋值；静态字符串可作为冒号参数源，动态表达式保留原文。\n\n"
        "注意：技能参数格式是项目自定义约定；部分参数还会被脚本拆成 `&`、`-` 等子字段。此导出保留原始字符串，不擅自解释全部语义。\n",
        encoding="utf-8")
    print(json.dumps({"enemies": len(master), "enemy_skill_rows": len(skill_params),
                      "placements": len(placements), "script_overrides": len(overrides),
                      "out": str(OUT)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
