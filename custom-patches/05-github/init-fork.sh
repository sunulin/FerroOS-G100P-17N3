#!/usr/bin/env bash
# ============================================================
# 首次搭建：在你已 clone 的 fork 根目录执行
# 用法：bash /path/to/FerroOS-custom-patches/05-github/init-fork.sh /path/to/FerroOS-custom-patches
# 作用：配置 upstream → 拷贝补丁与 workflow → 提交 → 推送（触发首次编译）
# 前提：本机 GitHub 已认证（gh 已登录，或 git credential 已配置）
# ============================================================
set -euo pipefail

PATCH_DIR="${1:-}"
[ -n "$PATCH_DIR" ] || { echo "用法: $0 <补丁包路径>" >&2; exit 1; }
PATCH_DIR="$(cd "$PATCH_DIR" && pwd)"
ROOT="$(pwd)"

echo "==> 源码根目录: $ROOT"
echo "==> 补丁包目录: $PATCH_DIR"

# 前置检查：确认在 fork 的源码树中
[ -f "$ROOT/feeds.conf.default" ] || { echo "ERROR: 当前目录不是 FerroOS 源码树" >&2; exit 1; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "ERROR: 当前目录不是 git 仓库" >&2; exit 1; }

origin_url=$(git remote get-url origin)
echo "==> origin: $origin_url"
case "$origin_url" in
  *Heroicus/ZWRT-G100S-17N3*) echo "ERROR: origin 指向上游，不是你的 fork，请先 clone 自己的 fork" >&2; exit 1 ;;
esac

# 1. upstream remote
if git remote get-url upstream >/dev/null 2>&1; then
  echo "==> upstream 已存在"
else
  echo "==> 添加 upstream"
  git remote add upstream https://github.com/Heroicus/ZWRT-G100S-17N3.git
fi

# 2. 确认工作区干净（避免把补丁改动误提交）
if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: 工作区有未提交改动，请先清理后再运行本脚本" >&2
  git status --short >&2
  exit 1
fi

# 3. 拷贝补丁目录与 workflow（仅新增文件）
echo "==> 拷贝补丁包到 custom-patches/"
if [ -d "$ROOT/custom-patches" ]; then
  echo "ERROR: custom-patches/ 已存在，请确认后再手动处理" >&2
  exit 1
fi
cp -r "$PATCH_DIR" "$ROOT/custom-patches"

mkdir -p "$ROOT/.github/workflows"
cp "$PATCH_DIR/05-github/build-custom.yml" "$ROOT/.github/workflows/build-custom.yml"

# 4. 只提交新增文件，绝不提交 feeds/defconfig 改动
echo "==> 提交新增文件"
git add custom-patches/ .github/workflows/build-custom.yml
git commit -m "Add custom FerroOS patches (14 packages) and build workflow"

# 5. 推送（触发首次编译）
echo "==> 推送到 fork 的 main（触发 build-custom.yml）"
git push origin main

echo ""
echo "首次搭建完成。接下来："
echo "  1) 打开你的 fork → Actions 页，确认 build-custom 正在运行"
echo "  2) 编译约需 2-5 小时（首次），完成后在 Artifacts 下载固件"
echo "  3) 以后上游更新，运行: bash custom-patches/05-github/sync-upstream.sh"
