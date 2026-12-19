#!/usr/bin/env bash
# ============================================================
# 本地编译脚本（Ubuntu 24.04 / WSL2）
# 套用补丁后，按上游流程生成三板固件
# ============================================================
set -euo pipefail

echo "==> [1/6] 安装依赖（Ubuntu 24.04）"
sudo apt-get update
sudo apt-get install -y \
  ack antlr3 asciidoc autoconf automake autopoint binutils bison build-essential \
  bzip2 ccache clang cmake cpio curl device-tree-compiler file flex gawk gettext \
  git gnutls-dev gperf haveged help2man intltool kmod libelf-dev libglib2.0-dev \
  libgmp3-dev libltdl-dev libmpc-dev libmpfr-dev libncurses-dev libpython3-dev \
  libreadline-dev libssl-dev libtool libyaml-dev libz-dev lld llvm mkisofs \
  ninja-build openssl p7zip p7zip-full patch pkgconf python3 python3-nacl \
  libjson-c-dev python3-pip python3-ply python3-docutils python3-pyelftools \
  qemu-utils re2c rsync scons squashfs-tools subversion swig texinfo uglifyjs \
  upx-ucl unzip wget xmlto xxd xz-utils zlib1g-dev zstd

echo "==> [2/6] 配置 Go bootstrap（适配上游 workflow 约束）"
go_root="$(go env GOROOT)"
printf 'CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT="%s"\n' "$go_root" > /tmp/go.config

echo "==> [3/6] 更新并安装 feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> [4/6] 二次部署 DNS guard（feeds install 重建软链后）"
bash "$(dirname "$0")/03-deploy-dns-guard.sh" "$(pwd)" "$(cd "$(dirname "$0")/.." && pwd)"

echo "==> [5/6] 生成 .config（复用上游 prepare-dual-profile.sh）"
tools/g100s-17n3/prepare-ksmbd.py --root "$PWD" || true
tools/g100s-17n3/prepare-cpufreq.sh
tools/g100s-17n3/prepare-luci-wireless.sh
tools/g100s-17n3/prepare-luci-theme.sh
tools/g100s-17n3/prepare-ttyd.sh
tools/g100s-17n3/prepare-dual-profile.sh /tmp/g100.config /tmp/go.config
cp /tmp/g100.config .config
make defconfig

echo "==> [6/6] 校验关键配置"
grep -Fxq 'CONFIG_SIGNED_PACKAGES=y' .config && echo "    OK: 签名包"
grep -Fxq 'CONFIG_USE_APK=y' .config && echo "    OK: APK 包管理"
grep -Fxq '# CONFIG_PACKAGE_kmod-tun is not set' .config && echo "    OK: kmod-tun 禁用"
grep -c '^CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_.*=y$' .config

echo ""
echo "==> 请人工核对后编译："
echo "    make menuconfig   # 确认 14 个包已勾选"
echo "    make -j4          # 或按内存下调 -j2"
echo "    make -j4 download # 若下载失败先单独拉源"
