#!/bin/bash
# ============================================================
# 修复 VNT 下载源（FerroOS / FanchmWrt 通用）
#
# 背景：feed 用 lmq8267/luci-app-vnt 的 tag 1.2.16，该 tag 内的
#   feeds/vnt/vnt/Makefile 里 wget URL 仍指向官方 vnt-dev/vnt，
#   且 tag 与文件名都少写一个 "v"：
#     .../download/1.2.16/vnt-aarch64-unknown-linux-musl-1.2.16.tar.gz
#   官方真实资产为 v1.2.16 且文件名带 v，故 404。
#
# 修复：改从 lmq8267/vnt-Redir 下载 1.2.16 预编译二进制：
#     .../download/v1.2.16/vnt-aarch64-unknown-linux-musl-v1.2.16.tar.gz
#   （已实测 HTTP 200，内含 vnt-cli）
# 执行时机：feeds install 之后、make download 之前。
# ============================================================
set -euo pipefail

ROOT="${1:-$PWD}"
VNT_MK="$ROOT/feeds/vnt/vnt/Makefile"

if [ ! -f "$VNT_MK" ]; then
  echo "::warning::VNT Makefile not found: $VNT_MK (skip)"
  exit 0
fi

python3 - "$VNT_MK" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()

target = ("https://github.com/lmq8267/vnt-Redir/releases/download/"
          "v$(PKG_VERSION)/$(PKG_NAME)-$(APP_ARCH)-v$(PKG_VERSION).tar.gz")

# tag 1.2.16：官方源 + tag/文件名都无 v（本次 404 的实际形态）
old1 = ("https://github.com/vnt-dev/vnt/releases/download/"
        "$(PKG_VERSION)/$(PKG_NAME)-$(APP_ARCH)-$(PKG_VERSION).tar.gz")
# main 分支：官方源 + 带 v（防止上游切换后回退）
old2 = ("https://github.com/vnt-dev/vnt/releases/download/"
        "v$(PKG_VERSION)/$(PKG_NAME)-$(APP_ARCH)-v$(PKG_VERSION).tar.gz")

for old in (old1, old2):
    s = s.replace(old, target)

open(p, 'w', encoding='utf-8').write(s)
PY

if ! grep -q 'lmq8267/vnt-Redir' "$VNT_MK"; then
  echo "::error::Failed to patch VNT download URL in $VNT_MK"
  grep -n 'wget' "$VNT_MK" || true
  exit 1
fi

echo "==> VNT download URL patched to lmq8267/vnt-Redir:"
grep -n 'wget' "$VNT_MK"
