#!/usr/bin/env python3
"""Regenerate the complete first-chapter RMXP-to-Godot data workflow."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "ProjectNeverMore"
STEPS = (
    "build_rmxp_runtime_database.py",
    "build_rmxp_event_slice.py",
    "build_forest_slice.py",
    "convert_rmxp_xp_autotile_demo.py",
    "build_migration_index.py",
)


def main() -> None:
    for step in STEPS:
        command = [sys.executable, "-B", str(PROJECT / "tools" / step)]
        print(f"\n==> {step}", flush=True)
        subprocess.run(command, cwd=ROOT, check=True)
    print("\nChapter 1 data workflow completed.", flush=True)


if __name__ == "__main__":
    main()
