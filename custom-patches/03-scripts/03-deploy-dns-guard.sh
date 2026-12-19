#!/usr/bin/env bash
# ============================================================
# 部署 DNS "装而不跑" 保护
# 两部分：
#  A. 构建期：中和 smartdns / mosdns / adguardhome feed 包中
#     会改写 dnsmasq 的 uci-defaults 脚本（改名加 .disabled 后缀，
#     使其不再被 uci-defaults 机制执行）。
#  B. 运行期：注入自定义 uci-defaults，强制 dnsmasq 保持 53 端口，
#     并确保三个 DNS 服务开机不自启。
# ============================================================
set -euo pipefail

ROOT="${1:-$(pwd)}"
PATCH_DIR="${2:-$(cd "$(dirname "$0")/.." && pwd)}"

echo "==> [A] 中和 feed 中改写 dnsmasq 的 uci-defaults"

# 逐个 feed 目录查找 DNS 包的 uci-defaults，改名禁用
neutralize_defaults() {
  local base="$1"
  [ -d "$base" ] || return 0
  find "$base" -type d -name 'uci-defaults' -print0 2>/dev/null | while IFS= read -r -d '' dir; do
    # 只处理属于 smartdns / mosdns / adguardhome 的路径
    case "$dir" in
      *smartdns*|*mosdns*|*adguard*) ;;
      *) continue ;;
    esac
    for f in "$dir"/*; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in *.disabled) continue ;; esac
      # 仅当脚本内容涉及 dnsmasq 改写才禁用
      if grep -qE 'dnsmasq|dns_redirect|listen_port|port.*53|server=' "$f"; then
        echo "    禁用: $f"
        mv "$f" "$f.disabled"
      fi
    done
  done
}

# 上游 feed（安装后由 feeds install 生成软链，故在 install 之后执行才有效）
for feed in packages luci passwall_packages passwall_luci mosdns; do
  neutralize_defaults "$ROOT/feeds/$feed"
done

echo "==> [B] 部署运行期保护脚本"
GUARD_DIR="$ROOT/package/diy/dns-guard/files/etc/uci-defaults"
mkdir -p "$GUARD_DIR"
cp "$PATCH_DIR/04-dns-guard/99-dns-guard" "$GUARD_DIR/99-dns-guard"
chmod 0755 "$GUARD_DIR/99-dns-guard"

# 让 package/diy/dns-guard 参与编译：Makefile 已随补丁提供
mkdir -p "$ROOT/package/diy/dns-guard"
cp "$PATCH_DIR/04-dns-guard/Makefile" "$ROOT/package/diy/dns-guard/Makefile"

echo "==> DNS guard 部署完成"
echo "    注意：[A] 的禁用动作必须在 './scripts/feeds install -a' 之后执行才生效"
echo "    （feeds install 会重建软链）。若你在 apply-patches 时还未 install feeds，"
echo "    请在 install 后重新运行本脚本一次。"
