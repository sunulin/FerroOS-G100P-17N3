#!/usr/bin/env bash
# ============================================================
# FerroOS 定制补丁 - 把 OpenWrt feed 默认 Go 工具链切到 1.27
# 原因：passwall 的 v2ray-plugin v5.57.0 go.mod 要求 go >= 1.26.11，
#       jjm2473/packages;istoreos-25.12 默认 GO_DEFAULT_VERSION=1.26
#       （实际补丁版本 1.26.9），无法满足；1.27.1 可覆盖。
# 用法：在 scripts/feeds install -a 之后执行
# ============================================================
set -euo pipefail

root="${1:-$PWD}"
mk="$root/feeds/packages/lang/golang/golang-values.mk"

if [[ ! -f "$mk" ]]; then
  echo "ERROR: $mk not found. Run after ./scripts/feeds install -a." >&2
  exit 1
fi

if grep -Eq '^GO_DEFAULT_VERSION:=1\.27([.-]|$)' "$mk"; then
  echo "==> Go default toolchain already set to 1.27"
  exit 0
fi

if ! grep -Eq '^GO_DEFAULT_VERSION:=1\.26([.-]|$)' "$mk"; then
  echo "ERROR: unexpected GO_DEFAULT_VERSION in $mk" >&2
  grep -n '^GO_DEFAULT_VERSION' "$mk" >&2 || true
  exit 1
fi

sed -i -E 's/^GO_DEFAULT_VERSION:=.*/GO_DEFAULT_VERSION:=1.27/' "$mk"
grep -Fxq 'GO_DEFAULT_VERSION:=1.27' "$mk"
echo "==> Go default toolchain switched to 1.27 (required by v2ray-plugin v5.57.0)"
