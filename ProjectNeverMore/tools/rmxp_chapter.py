"""Shared helpers for chapter-bounded RMXP export projections."""

from __future__ import annotations

import csv
from pathlib import Path


def chapter_map_ids(map_index_path: Path, chapter_id: int = 130) -> tuple[int, ...]:
    with map_index_path.open("r", encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    children: dict[int, list[int]] = {}
    known_ids: set[int] = set()
    for row in rows:
        map_id = int(row["地图ID"])
        parent_id = int(row.get("父地图ID") or 0)
        known_ids.add(map_id)
        children.setdefault(parent_id, []).append(map_id)
    if chapter_id not in known_ids:
        raise ValueError(f"Chapter map {chapter_id} is missing from {map_index_path}")
    result: set[int] = set()
    pending = [chapter_id]
    while pending:
        map_id = pending.pop()
        if map_id in result:
            continue
        result.add(map_id)
        pending.extend(children.get(map_id, []))
    return tuple(sorted(result))
