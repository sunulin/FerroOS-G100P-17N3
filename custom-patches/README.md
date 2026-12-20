# FerroOS 定制补丁包 · G100P-17N3

基于 `Heroicus/ZWRT-G100S-17N3`（FerroOS 铁核，iStoreOS 25.12 / Linux 7.3.8）的定制补丁，用于生成你自己的刷机包。

## 最终包清单（14 个，OFA 与 eMMC 已按你的决定移除）

| # | 包 | 来源 | 状态 |
|---|---|---|---|
| 1 | passwall | 新增 feed `Openwrt-Passwall/openwrt-passwall` | 需编译 |
| 2 | VNT 1.2.16 | 新增 feed `lmq8267/luci-app-vnt` 分支 `1.2.16` | 需编译 |
| 3 | EasyTier | 新增 feed `EasyTier/luci-app-easytier` | 需编译 |
| 4 | ZeroTier | 上游 packages feed 已有 | 直接勾选 |
| 5 | vantage 主题 | 新增 feed `anothaDev/luci-theme-vantage` | 需编译 |
| 6 | VirtualHere | 新增 feed `altman08/luci-app-virtualhere` | 需编译（二进制需自行部署） |
| 7 | lucky | 新增 feed `sirpdboy/luci-app-lucky` | 需编译 |
| 8 | 终端 ttyd | **上游已内置** | 无需操作 |
| 9 | p910nd | 上游 packages/luci feed 已有 | 直接勾选 |
| 10 | AdGuard Home | 上游 packages/luci feed 已有 | **装而不跑** |
| 11 | smartdns | 上游 packages/luci feed 已有 | **装而不跑** |
| 12 | mosdns | 新增 feed `sbwml/luci-app-mosdns` 分支 `v5` | **装而不跑** |
| 13 | wireguard | 注入脚本从 openwrt/openwrt（wireguard-tools）与 openwrt/luci（luci-proto-wireguard）拉取；kmod-wireguard 需内核支持 | 需编译 |
| 14 | tailscale | 上游 packages feed 已有 | 需编译 |

**装而不跑的实现**：构建期禁用三套 DNS 插件改写 dnsmasq 的 `uci-defaults`；运行期 `dns-guard` 强制 dnsmasq 独占 53、清掉上游转发、三个服务保持 disable。将来要用时，手动 `enable` 对应服务并配置好转发链即可。

## 关键约束（务必先读）

1. **kmod-tun 已改为真实内核包（第一次编译失败后的修复）**：上游标准 `KernelPackage/tun` 被 `@!TARGET_zte` 禁掉，另用 `kmod-npu-tun` 的 `PROVIDES:=kmod-tun` 虚拟顶替——这套机制在 OpenWrt 25.12 Kconfig 下与 78 个 `+kmod-tun` 依赖（tailscale/zerotier/vnt/easytier/sing-box/openvpn…）形成循环依赖，`make defconfig` 报 `recursive dependency detected` 而失败。`05-fix-kmod-tun.sh` 已修复：放开标准 tun 的平台限制并挂上 `+kmod-zte-npu`，删除 npu-tun 虚拟包，`.config` 中显式 `CONFIG_PACKAGE_kmod-tun=y`。实际加载的仍是同一个 `tun.ko` + NPU 驱动，加速路径不变。workflow 门禁已同步改为检查 `kmod-tun=y`。
2. **三块板 defconfig 必须完全一致**：`prepare-dual-profile.sh` 会校验，除设备选择行外任何差异都会报错。补丁已对三个 defconfig 同步追加。
3. **只建议做 512M 版**：14 个包 + passwall 核心库，256M 版（213M 可用）几乎肯定溢出。补丁同时套用三板，但 256M 编译可能因空间失败——失败时从 defconfig 移除 `-256m` 设备行即可。
4. **Go 版本**：mosdns v5 需要 Go 1.25+，v2ray-plugin v5.57.0 的 `go.mod` 要求 Go >= 1.26.11；feed 默认 Go 1.26.9 不满足。CI 已用 `07-use-go-127.sh` 把目标工具链切到 1.27.1；本地编译请装 Go 1.27.1。
5. **Rust 目标**：`zte-core` 用 Rust 交叉编译，需 `rustup target add aarch64-unknown-linux-musl`（CI 已自动执行）。
6. **签名**：上游 APK/kmod 签名密钥为官方私有，你的 fork 无法复用。同源码树编译的包无签名问题；但在线 kmod 源 URL 指向官方，运行时可能拉取失败——因所有 kmod 已编进固件，不影响使用。
7. **VirtualHere**：`luci-app-virtualhere` 只是管理界面，需自行部署官方 VirtualHere 二进制（闭源）。

## 套用步骤

```bash
# 1. fork 上游仓库到你自己的 GitHub，然后 clone
git clone https://github.com/<你的账号>/ZWRT-G100S-17N3.git
cd ZWRT-G100S-17N3

# 2. 套用本补丁包（把你下载的 FerroOS-custom-patches 放在上层目录）
bash ../FerroOS-custom-patches/03-scripts/01-apply-patches.sh ../FerroOS-custom-patches

# 3. 按 README 编译（或参考 03-scripts/04-build.sh）
```

补丁包会依次完成：备份原文件 → 追加 feeds → 注入 wireguard → 同步追加三板 defconfig → 部署 DNS guard。

## 文件结构

```
FerroOS-custom-patches/
├── README.md
├── 01-feeds/
│   └── feeds.conf.default.append       # 追加软件源
├── 02-config/
│   └── custom-packages.config           # 14 个包 .config 勾选
├── 03-scripts/
│   ├── 01-apply-patches.sh              # 主套用脚本
│   ├── 02-inject-wireguard.sh           # wireguard 注入
│   ├── 03-deploy-dns-guard.sh           # DNS guard 部署
│   ├── 04-build.sh                      # 编译参考脚本
│   ├── 05-fix-kmod-tun.sh               # 修复 kmod-tun Kconfig 循环依赖
│   └── 07-use-go-127.sh                 # 把目标 Go 工具链切到 1.27
├── 04-dns-guard/
│   ├── Makefile                         # dns-guard 包定义
│   └── 99-dns-guard                     # 运行期保护 uci-defaults
└── 05-github/
    ├── build-custom.yml                 # 定制编译 workflow（自签密钥 + 跳过官方门禁）
    ├── init-fork.sh                     # 首次搭建：配置远程 + 提交 + 推送
    └── sync-upstream.sh                 # 同步上游并触发重新编译
```

## GitHub 上传与跟随上游更新（A 方案）

### 核心机制

正式生成库为 **`sunulin/FerroOS-G100P-17N3`**（独立仓库，已从旧 fork 复制完整 git 历史）。它虽不是 GitHub 意义上的 Fork，但已配置 `upstream` remote 指向 `Heroicus/ZWRT-G100S-17N3`，`sync-upstream.sh` 通过 `git fetch upstream && merge` 同样能跟随上游更新，效果与 Fork 一致。固件只在这个库编译，不涉及 HG5585F-CU 等其他仓库。

| 环节 | 做法 | 是否自动 |
|---|---|---|
| 同步上游 | 本地 `git fetch upstream && git merge upstream/main`，或用 GitHub 网页 "Sync fork" | 手动/点击 |
| 重新出包 | 推送到 fork 的 main 触发 `build-custom.yml` 自动编译 | 自动 |
| 补丁生效 | CI 每次全新 checkout 后临时应用，不写入 git 历史 | 自动 |

**关键原则：补丁改动永远不 commit 进源码树。** 只把 `custom-patches/` 目录和 `.github/workflows/build-custom.yml` 作为新增文件提交。这样你的 main 相对上游只多两个新路径，merge 上游时几乎零冲突。

### 一次性搭建

```bash
# 1. clone 正式生成库
git clone https://github.com/sunulin/FerroOS-G100P-17N3.git
cd FerroOS-G100P-17N3
# 2. 确认 upstream 已指向上游（新库已预配置）
git remote add upstream https://github.com/Heroicus/ZWRT-G100S-17N3.git 2>/dev/null || true

# 3. 一键完成：配置 upstream + 拷贝补丁/workflow + 提交 + 推送
#    前提：本机 GitHub 已认证（gh login 或 git credential 已配置）
bash /path/to/FerroOS-custom-patches/05-github/init-fork.sh /path/to/FerroOS-custom-patches
# push 会自动触发第一次编译
```

### 之后每次上游更新

```bash
bash custom-patches/05-github/sync-upstream.sh
# 脚本会：fetch → merge upstream → push → 触发重新编译
```

或直接在 GitHub 网页点 "Sync fork" → "Update branch"，同样触发编译。

### 签名：为什么不能用官方 workflow

上游官方 workflow 有一道硬门禁：`stage-dual-release.sh` 第 9 行把 APK 公钥指纹写死为官方值，第 12 行禁止 CI 环境下用其他密钥；官方私钥通过 secret `APK_SIGNING_KEY_PEM` 注入。fork 拿不到官方私钥，照搬会因缺 secret 失败。

定制方案（`build-custom.yml` 已实现）：
- 编译时**自生成**一把 APK 签名密钥，公钥编进固件、私钥仅本次构建使用；
- 跳过官方发版校验，直接产出 `sysupgrade.bin` + RAM 过渡包 `.itb`；
- **代价**：无法使用官方在线 kmod 源（但所有 kmod 已同批编进固件，不影响使用）；OTA 在线升级需自行维护，建议只做手动刷机升级。

### 编译产物

每次构建结束，在 Actions 运行页底部 Artifacts 下载 `ferroos-custom-<commit>`，含三块板的 sysupgrade.bin、transit.itb 和 SHA256SUMS。首次刷机用对应板型的 RAM 过渡包 `.itb`，日常升级用 `sysupgrade.bin`。

## 合规提示

passwall 等代理工具请仅在合规场景下使用。本项目为个人技术定制，遵守各开源组件许可证（GPL-2.0 等）。
