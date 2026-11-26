#!/usr/bin/env bash
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "错误：请在项目 Git 仓库内运行此脚本。" >&2
  exit 1
}
cd "$repo_root"

if ! git remote get-url origin >/dev/null 2>&1; then
  echo "错误：尚未配置名为 origin 的 GitHub 远程仓库。" >&2
  echo "先运行：git remote add origin <你的GitHub仓库地址>" >&2
  exit 1
fi

git add -A
if git diff --cached --quiet; then
  echo "没有新的文件变更，无需提交。"
  exit 0
fi

if [[ $# -gt 0 ]]; then
  message="$*"
else
  message="backup: $(date '+%Y-%m-%d %H:%M:%S')"
fi

git commit -m "$message"
git push -u origin HEAD
