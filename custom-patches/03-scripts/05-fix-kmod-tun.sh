#!/usr/bin/env bash
# ============================================================
# 修复 Kconfig 循环依赖（recursive dependency detected, 78 个包）
#
# 根因（已从源码 + CI 日志双向核实）：
#   1) 标准 KernelPackage/tun 在 netsupport.mk 里 DEPENDS:=@!TARGET_zte，
#      在 zte 平台被显式禁掉；
#   2) 上游又在 zte.mk 里定义 KernelPackage/npu-tun，用 PROVIDES:=kmod-tun
#      虚拟顶替；
#   3) OpenWrt 25.12 Kconfig 下，这个「平台禁用 + 虚拟顶替」组合让
#      PACKAGE_kmod-tun 出现自引用环，所有 +kmod-tun 依赖
#      （tailscale/zerotier/vnt/easytier/sing-box/openvpn/gnunet…）
#      在 make defconfig 阶段集体报 recursive dependency detected。
#
# 修复（不改变实际产物）：
#   - 放开标准 tun 的 @!TARGET_zte 限制，改为依赖 +kmod-zte-npu，
#     让它在 zte 平台成为真实可用的 kmod-tun（加载同一个 tun.ko，
#     NPU 加速路径由 kmod-zte-npu 保留）；
#   - 删除 zte.mk 里的整个 npu-tun 虚拟包定义（含 PROVIDES），
#     保证源码树里只有一个 kmod-tun，无虚拟别名。
#
# 结果： CONFIG_PACKAGE_kmod-tun=y 指向真实内核包，
#       全部 +kmod-tun 依赖正常解析，Kconfig 环消失。
# ============================================================
set -euo pipefail

ROOT="${1:-$(pwd)}"
NETSUPPORT="$ROOT/package/kernel/linux/modules/netsupport.mk"
ZTE_MK="$ROOT/package/kernel/linux/modules/zte.mk"

for f in "$NETSUPPORT" "$ZTE_MK"; do
  [ -f "$f" ] || { echo "ERROR: 找不到 $f"; exit 1; }
done

echo "==> 修复 kmod-tun Kconfig 循环依赖"

# 幂等检查：标准 tun 已放开且 npu-tun 已删除则跳过
if grep -A4 '^define KernelPackage/tun$' "$NETSUPPORT" | grep -q 'kmod-zte-npu' \
   && ! grep -q '^define KernelPackage/npu-tun$' "$ZTE_MK"; then
  echo "    已修复过，跳过"
  exit 0
fi

python3 - "$NETSUPPORT" "$ZTE_MK" <<'PY'
import sys, pathlib, re

net = pathlib.Path(sys.argv[1])
zte = pathlib.Path(sys.argv[2])

# --- 1) 放开标准 tun 的平台限制，挂上 NPU 依赖 ---
s = net.read_text(encoding="utf-8")
# 精确定位 tun 定义块内的 DEPENDS 行，避免误改其它包
m = re.search(r"(define KernelPackage/tun\n)(.*?)(\nendef)", s, flags=re.S)
if not m:
    sys.exit("ERROR: netsupport.mk 中未找到 KernelPackage/tun 定义")
block = m.group(2)
if "kmod-zte-npu" not in block:
    block2 = re.sub(r"DEPENDS:=[^\n]*", "DEPENDS:=+kmod-zte-npu", block, count=1)
    block2 = block2.replace("TITLE:=Universal TUN/TAP driver",
                            "TITLE:=Universal TUN/TAP driver (NPU accelerated)")
    s = s[:m.start(2)] + block2 + s[m.end(2):]
    net.write_text(s, encoding="utf-8")
    print("    netsupport.mk: 标准 tun 改为 DEPENDS:=+kmod-zte-npu（真实包，zte 可用）")
else:
    print("    netsupport.mk: 已处理过")

# --- 2) 删除 zte.mk 里的 npu-tun 虚拟包定义（整块） ---
z = zte.read_text(encoding="utf-8")
pat = re.compile(
    r"\ndefine KernelPackage/npu-tun\b.*?\n\$\(eval \$\(call KernelPackage,npu-tun\)\)\n",
    flags=re.S)
z2, n = pat.subn("\n", z)
if n:
    zte.write_text(z2, encoding="utf-8")
    print(f"    zte.mk: 已删除 {n} 处 npu-tun 虚拟包定义（含 PROVIDES:=kmod-tun）")
else:
    print("    zte.mk: 未找到 npu-tun 定义（可能已删除）")
PY

# 校验改写结果
grep -A5 '^define KernelPackage/tun$' "$NETSUPPORT" | grep -q 'kmod-zte-npu' || { echo "ERROR: 标准 tun 未正确挂上 NPU 依赖"; exit 1; }
! grep -q '^define KernelPackage/npu-tun$' "$ZTE_MK" || { echo "ERROR: npu-tun 定义仍存在"; exit 1; }
! grep -q 'PROVIDES:=kmod-tun' "$ZTE_MK" "$NETSUPPORT" || { echo "ERROR: PROVIDES:=kmod-tun 仍存在"; exit 1; }

echo "==> kmod-tun 修复完成"
echo "    实际加载: tun.ko + kmod-zte-npu（NPU 加速路径保留）"
echo "    源码树仅保留一个真实 kmod-tun，Kconfig 循环依赖已解除"
