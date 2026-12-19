#!/usr/bin/env bash
# ============================================================
# 同步上游更新到你的 fork（在本地 clone 的 fork 根目录执行）
# 每次上游 FerroOS 发布新版本后运行，再 push 触发定制 workflow 重新出包
# ============================================================
set -euo pipefail

UPSTREAM="https://github.com/Heroicus/ZWRT-G100S-17N3.git"
BRANCH="main"

echo "==> 检查工作区是否干净（补丁改动不应 commit，CI 每次全新 checkout）"
if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: 工作区有未提交改动，请先处理（不要提交 feeds.conf.default / configs/*.defconfig 的补丁改动）" >&2
  git status --short >&2
  exit 1
fi

if git remote get-url upstream >/dev/null 2>&1; then
  echo "==> upstream remote 已存在"
else
  echo "==> 添加 upstream remote"
  git remote add upstream "$UPSTREAM"
fi

echo "==> 抓取上游更新"
git fetch upstream

echo "==> 合并上游到 $BRANCH"
git checkout "$BRANCH"
git merge "upstream/$BRANCH" --no-edit

echo "==> 推送到你的 fork（触发 build-custom.yml 自动编译）"
git push origin "$BRANCH"

echo ""
echo "同步完成。接下来："
echo "  1) 到 GitHub Actions 页面确认 build-custom 已触发"
echo "  2) 编译完成后下载 artifact（sysupgrade.bin + transit.itb）"
echo "  3) 若上游改了 feeds 结构导致补丁冲突，重跑 01-apply-patches.sh 前先比对差异"
