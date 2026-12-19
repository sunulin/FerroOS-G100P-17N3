#!/usr/bin/env bash
# ============================================================
# 注入 wireguard 相关包
# 已核实官方仓库路径（openwrt-25.12）：
#   wireguard-tools  -> openwrt/openwrt : package/network/utils/wireguard-tools
#   kmod-wireguard   -> 内核模块，FerroOS 内核已含 CONFIG_WIREGUARD，需确认 menuconfig
#   luci-proto-wireguard -> openwrt/luci : protocols/luci-proto-wireguard
#   rpcd-mod-wireguard   -> 上游 jjm2473/packages : utils/rpcd-mod-wireguard（已有）
# 上游 jjm2473 packages/luci feed 均不含这些，故从官方仓库拉取。
# ============================================================
set -euo pipefail

ROOT="${1:-$(pwd)}"
BRANCH="openwrt-25.12"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

inject() {
  local repo="$1" srcpath="$2" dstname="$3"
  echo "==> 拉取 $repo :: $srcpath"
  git clone --depth 1 --branch "$BRANCH" --filter=blob:none --sparse \
    "https://github.com/$repo.git" "$TMP/$dstname-src" >/dev/null 2>&1 || {
      echo "    WARN: clone 失败，跳过 $dstname"; return 0; }
  ( cd "$TMP/$dstname-src" && git sparse-checkout add "$srcpath" >/dev/null 2>&1 ) || true
  local src="$TMP/$dstname-src/$srcpath"
  if [ -d "$src" ]; then
    rm -rf "$ROOT/package/custom-$dstname"
    cp -a "$src" "$ROOT/package/custom-$dstname"
    echo "    已注入 package/custom-$dstname"
  else
    echo "    WARN: 源路径不存在，跳过 $dstname"
  fi
}

# 1. wireguard-tools（来自 openwrt/openwrt 主仓库）
inject "openwrt/openwrt" "package/network/utils/wireguard-tools" "wireguard-tools"

# 2. luci-proto-wireguard（来自 openwrt/luci）
inject "openwrt/luci" "protocols/luci-proto-wireguard" "luci-proto-wireguard"

# 3. kmod-wireguard 说明
echo "==> kmod-wireguard 处理"
echo "    FerroOS 内核（configs/zwrt-os-2.0-kernel.config）需包含 CONFIG_WIREGUARD=m"
echo "    若 make menuconfig 中无 kmod-wireguard："
echo "      在 KernelPackages 中手动添加，或检查内核 config 是否开启 WIREGUARD。"
echo "    注意：kmod-wireguard 属内核模块，必须与固件同源码树编译以满足签名校验。"

echo "==> wireguard 注入完成"
echo "    请在 make menuconfig 确认："
echo "      CONFIG_PACKAGE_wireguard-tools=y"
echo "      CONFIG_PACKAGE_luci-proto-wireguard=y"
echo "      CONFIG_PACKAGE_kmod-wireguard=y"
