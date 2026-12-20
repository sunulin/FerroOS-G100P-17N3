#!/usr/bin/env bash
# ============================================================
# 修复 apk 装包冲突：
#   "luci-app-mosdns: trying to overwrite etc/init.d/mosdns owned by mosdns"
# 两个包都提供 /etc/init.d/mosdns 时 apk 拒绝安装。
#
# 智能处理：只在「核心 mosdns 包确实会安装 init 脚本」时才移除
# luci-app-mosdns 自带的那份。判定依据是核心包 Makefile 的 install 段
# 是否含 "etc/init.d/mosdns"（init 可能来自 $(PKG_BUILD_DIR)，feed 树里
# 没有实体文件，故不能靠 find 文件判断，必须看 Makefile）：
#   - FanchmWrt：核心 mosdns（immortalwrt 5.3.3）install 段含 etc/init.d/mosdns
#                → 需删 luci 那份
#   - FerroOS：核心 mosdns（sbwml 5.3.4）只装二进制、无 init
#                → init 全靠 luci 包，不能删，否则 mosdns 无启动脚本
#
# 幂等：重复执行不报错，删过就跳过。
# 必须在 ./scripts/feeds install -a 之后执行。
# ============================================================
set -euo pipefail

ROOT="${1:-$(pwd)}"

echo "==> [mosdns-init] 检查核心 mosdns 包是否会安装 init 脚本"

# 找核心 mosdns 包的 Makefile（排除 luci-app-mosdns 自身）
core_mk=""
while IFS= read -r -d '' mk; do
  case "$mk" in
    */luci-app-mosdns/*) continue ;;
  esac
  # 只看 mosdns 包目录本身的 Makefile
  case "$mk" in
    */mosdns/Makefile|*/net/mosdns/Makefile) core_mk="$mk"; break ;;
  esac
done < <(find "$ROOT/feeds" -type f -name Makefile -path '*mosdns*' -print0 2>/dev/null || true)

core_provides_init=0
if [ -n "$core_mk" ]; then
  echo "    核心包 Makefile: $core_mk"
  # 取 install 段到下一个 define/endef 之间，判断是否安装 etc/init.d/mosdns
  if awk '/define Package\/mosdns\/install/{f=1} f{print} f&&/^endef/{exit}' "$core_mk" \
     | grep -q 'etc/init.d/mosdns'; then
    core_provides_init=1
    echo "    核心包 install 段含 etc/init.d/mosdns → 会提供 init"
  else
    echo "    核心包 install 段无 init → init 仅由 luci 包提供"
  fi
else
  echo "    未找到核心 mosdns Makefile，保守起见不改动 luci 包"
fi

if [ "$core_provides_init" -ne 1 ]; then
  echo "==> [mosdns-init] 无需删除 luci 包 init，跳过"
  exit 0
fi

echo "==> [mosdns-init] 核心包已提供 init，移除 luci-app-mosdns 自带那份以避免 apk 冲突"

removed=0
while IFS= read -r -d '' f; do
  echo "    移除: $f"
  rm -f "$f"
  removed=$((removed + 1))
done < <(find "$ROOT/feeds" -type f -path '*/luci-app-mosdns/root/etc/init.d/mosdns' -print0 2>/dev/null || true)

echo "==> [mosdns-init] 完成，移除 $removed 个文件"
