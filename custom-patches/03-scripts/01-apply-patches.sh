#!/usr/bin/env bash
# ============================================================
# FerroOS 定制补丁 - 主套用脚本
# 在 fork 后的源码树根目录执行（Linux / WSL / Ubuntu 24.04）
# 作用：注入 feeds、注入 wireguard 包、套用 .config、部署 DNS guard
# ============================================================
set -euo pipefail

PATCH_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="$(pwd)"

echo "==> 补丁目录: $PATCH_DIR"
echo "==> 源码根目录: $ROOT"

# 前置检查：确认在 FerroOS 源码树中
[ -f "$ROOT/feeds.conf.default" ] || { echo "ERROR: 当前目录不是 FerroOS 源码树（缺 feeds.conf.default）" >&2; exit 1; }
[ -f "$ROOT/configs/g100s-17n3-istoreos-25.12.defconfig" ] || { echo "ERROR: 缺上游 defconfig" >&2; exit 1; }

# ---------- 1. 备份 ----------
echo "==> [1/5] 备份关键文件"
cp -n "$ROOT/feeds.conf.default" "$ROOT/feeds.conf.default.orig"
for d in g100s-17n3 g100p-17n3-256m g100p-17n6; do
  cp -n "$ROOT/configs/${d}-istoreos-25.12.defconfig" \
        "$ROOT/configs/${d}-istoreos-25.12.defconfig.orig"
done

# ---------- 2. 注入 feeds ----------
echo "==> [2/5] 追加软件源"
# 去重：若已套用过则跳过
if grep -q 'passwall_packages' "$ROOT/feeds.conf.default"; then
  echo "    feeds 已包含定制源，跳过追加"
else
  cat "$PATCH_DIR/01-feeds/feeds.conf.default.append" >> "$ROOT/feeds.conf.default"
fi

# ---------- 3. 注入 wireguard 包 ----------
echo "==> [3/5] 从 openwrt-25.12 注入 wireguard 相关包"
bash "$PATCH_DIR/03-scripts/02-inject-wireguard.sh" "$ROOT"

# ---------- 4. 套用 .config 到三块板 defconfig ----------
echo "==> [4/5] 追加 .config 勾选到三块板 defconfig"
for d in g100s-17n3 g100p-17n3-256m g100p-17n6; do
  cfg="$ROOT/configs/${d}-istoreos-25.12.defconfig"
  if grep -q 'CONFIG_PACKAGE_luci-app-passwall=y' "$cfg"; then
    echo "    $d 已套用，跳过"
    continue
  fi
  cat "$PATCH_DIR/02-config/custom-packages.config" >> "$cfg"
done

# ---------- 5. 部署 DNS guard ----------
echo "==> [5/5] 部署 DNS uci-defaults 保护脚本"
bash "$PATCH_DIR/03-scripts/03-deploy-dns-guard.sh" "$ROOT" "$PATCH_DIR"

echo ""
echo "==> 补丁套用完成。下一步："
echo "    1) 检查 feeds:  cat feeds.conf.default"
echo "    2) 更新 feeds:  ./scripts/feeds update -a && ./scripts/feeds install -a"
echo "    3) 生成配置:    按上游 workflow 方式 prepare-dual-profile.sh + make defconfig"
echo "    4) 编译:        make -j4"
echo "    详见 README.md"
