# FerroOS v4.0.4（铁核）· 中兴 **G100P-N3** 定制固件（原 G100 系列社区固件）

> **本仓库是面向中兴 ZXEN G100P-N3（ZX279133 + ZX279201/UX3326S mini-OLT + MT7916 Wi-Fi 6）的 FerroOS 4.0.4 定制分支**，在上游 G100 系列固件基础上加入了本机移植与 FTTR 下联修复：
>
> - 新增 `zte,g100p-n3` 板级支持（DTS / 默认配置 / LED / 镜像与升级脚本 / ferro-apid 板级能力），并给 `g100s-17n3.dts` 增加 `zte,gpio-init`（驱动置高 ZX279201 GPIO3/4，否则 mini-OLT 解调随机、从光猫卡在 O3）
> - FTTR 从光猫（G1612 等）可完整注册上线：稳态 BWmap 每次 poll 刷新（OMCI stop-and-wait 可过）、provisioning 期 250 ms 轮询，OMCI 下发成功到 `OMCI_SYNCED`
> - 「无线 → FTTR 从光猫」与「无线 → Mesh 组网」页面支持逐台/逐节点管理：改别名/白名单、重启 ONU、隔离/解除隔离、删除登记、移除节点
> - 实机排障与验证记录见 [`docs/architecture/11-fttr-1p244g-native-probe-zh.md`](docs/architecture/11-fttr-1p244g-native-probe-zh.md)（§38–§41）

[![Release v4.0.4](https://img.shields.io/badge/release-v4.0.4-2563eb)][release] [![OpenWrt 25.12.6](https://img.shields.io/badge/OpenWrt-25.12.6-0f766e)](https://openwrt.org/) [![0 LuCI · Pure Rust](https://img.shields.io/badge/Control%20Plane-Pure%20Rust%20%C2%B7%200%20LuCI-ea580c)][release] [![Linux 7.3.8](https://img.shields.io/badge/Linux-7.3.8-334155)][kmods]

**FerroOS（铁核）** 是面向中兴 ZX279133 平台 G100 系列光猫的纯 Rust 驱动 Wi-Fi 7 & FTTR 全光路由社区固件（前身为 ZWRT G100 系列）。自 **`v4.0`** 起彻底告别 LuCI / iStoreOS / Lua，由纯 Rust 后台 **`ferro-apid`** 直接托管 Web 界面与原生硬件遥测，统一管理光纤接入、ZFP V4.0 硬件转发、Wi-Fi 7 MLO/MRU/WOE、下联 FTTR 光口、DDNSTO 与硬件加速 IPsec 网关。

> **发布状态：`v4.0.4` 正式版** · OTA 稳定频道序号 `404` · 内核 `Linux 7.3.8 r26`（零内核/DTS/CMA 改动，与 `4.0.1`–`4.0.3` ABI 逐位一致）。
> 512M 实机用户态内存 **`AnonPages 8.3 MiB`**（较旧架构降幅 **-77.8%**），开机稳定可用内存 **`~238 MiB`**，空闲 CPU **`~3%`**。禾扬 256M（`01,25`）仍仅开放内存识别与只读备份。

**[下载 v4.0.4][release]** · **[常见问题与排障速查（提问前必看！）](docs/FAQ_TROUBLESHOOTING_ZH.md)** · [SHA-256 校验清单][sums] · [安装与迁移指南](docs/INSTALL_GUIDE_ZH.md) · [256M 移植指南](docs/G100P_256M_PORT_ZH.md) · [OTA 清单][ota] · [v3.3.1 LuCI 传统版][v331]

---

## 新用户 & 升级必看（30 秒避坑）

1. **后台地址与默认密码（别再输 `password` 或点 `/cgi-bin/luci`！）**：
   - **Web 入口**：直接访问 **`http://<管理IP>/`**（自动跳转 `/ferro/`，旧版 `/cgi-bin/luci` 书签在 4.0 已移除，遇缓存异常请 `Ctrl+F5`）。
   - **全新刷机默认 IP**：`G100S/P-17N3 512M` 为 **`192.168.100.1`**；`G100P-N3 256M` 与 `G100P-17N6` 为 **`192.168.1.1`**（保留配置升级沿用你原设定的 LAN IP）。
   - **默认密码**：全新刷机 / 恢复出厂后 **`root` 为空密码**，登录页留空直接登录，进后台自动弹窗设密码；保留配置升级沿用原系统 `root` 密码。
2. **4.0.x 与 3.3.1 怎么选？**
   - **`v4.0.4`（推荐主力版）**：纯 Rust 零 LuCI，超低内存（可用 ~238 MB）+ ~3% 空闲 CPU + Apple 风格原生控制台 + 一键满速优化 + 10 项可选插件按需开关 + 内置网页端 APK 软件包管理；
   - **[`v3.3.1`][v331]（LuCI / iStoreOS 传统版）**：若你强依赖 `luci-app-passwall`、`luci-app-daed` 等带 LuCI 网页界面的第三方插件，可继续使用保留在 Release 中的 `v3.3.1`（含完整 LuCI + eBPF/BTF 内核支持）。
3. **遇到登录、光口拨号（`O2/O3/EPON_WAIT_LINK`）、获取不到 IP、装插件等问题**：请先查阅 **[常见问题与排障速查手册](docs/FAQ_TROUBLESHOOTING_ZH.md)**。

---

## 选择固件

**先分 17N3 / 17N6，再用 `cat /proc/mtd` 看闪存。** 原厂看 `whole flash`：`20000000` 为 512M，`10000000` 为 256M；已迁移看 `ubi`：`1d000000` 选 512M，`0d500000` 选 256M。原厂双系统、有 `rescue` 分区或布局不符的设备不要直接升级。

**256M 还要核对闪存型号**：Winbond W25N02GV（`ef,aa,22`）继续使用下表流程。禾扬 HYF2GQ4UTACAE（`01,25,01,25`）仅限[只读备份和临时内存启动](docs/G100P_256M_PORT_ZH.md)，请勿写入过渡包、启动环境或正式固件。

### 适用机型与布局

| 版本 | 适用机型与布局 | 同布局升级 | 首次迁移 |
| --- | --- | --- | --- |
| **G100S/P-17N3 512M 版本**<br>`zte,g100s-17n3` | G100S-17N3 及 512M 版 G100P-N3<br>464M 可用单区 · compat 2.0 · 默认 IP `192.168.100.1` | [G100SP-17N3-512M-sysupgrade.bin][n3-512-bin] | [RAM 过渡包][n3-512-ram] · [指南](docs/INSTALL_GUIDE_ZH.md) |
| **G100S/P-17N3 256M 版本**<br>`zte,g100p-n3-256m` | 256M 闪存版 G100P-N3<br>213M 可用单区 · compat 1.0 · 默认 IP `192.168.1.1` | [G100SP-17N3-256M-sysupgrade.bin][n3-256-bin] | [RAM 过渡包][n3-256-ram] · [指南](docs/G100P_256M_PORT_ZH.md) |
| **G100S/P-17N6 512M 版本**<br>`zte,g100p-17n6` | G100P-17N6，`vid=11`，512M 闪存 / 464M 可用单区，compat 2.0，默认 IP `192.168.1.1`。GN28L96 支持 `xgpon` / `xgspon` / `10gepon_sym`。 | [G100SP-17N6-512M-sysupgrade.bin][n6-bin] | [RAM 过渡包][n6-ram] · [指南](docs/INSTALL_GUIDE_ZH.md#n6-transit) |

### 刷机与硬件红线

- **17N6 与 17N3 即使闪存容量相同也绝对不能互刷**；
- **过渡包 `*-transit.itb` 仅用于启动内存系统，严禁上传到日常网页升级页面**，日常升级请用同板型 `*-sysupgrade.bin` 或直接在线 OTA；
- 同一 ZX279133 主控不代表分区、网口和光模块相同，切勿将上表固件刷入其他型号光猫；
- 本固件专注于光路由 / Wi-Fi 7 / 硬件转发与下联光口，**不支持也不计划适配模拟电话口（FXS / VoIP / RJ11）**。

---

## v4.0 系列更新日志

### v4.0.4（当前最新 · `seq=404`）
- **修复远程登录报 `403 cross-origin or scheme-downgrade login rejected`**：完整支持通过 **DDNSTO、Lucky、Nginx、Caddy、Cloudflare Tunnel、FRP、Tailscale** 等 HTTPS 反向代理/穿透（含 `:8443` 等非标端口及改写 `Host` 为 `127.0.0.1`/内网 IP 的代理）远程登录与登录后全部保存/开关写操作，同时严格保留跨站 CSRF（`cross-site` / `Referer` 错配）与强制 HTTPS 降级 `403` 拦截。
- **内核 ABI 零变动**：沿用 `Linux 7.3.8 r26`，`kmods/v4.0.4` 完整签名同步。

### v4.0.3（`seq=403`）
- **FTTR `zwrt-olt` 实时态读取修复**（致谢 [mayipashu](https://github.com/mayipashu) PR `#28`）：`ferro-apid` 优先读取 `/var/run/zwrt-olt/state.json`（含 `/proc/<pid>` 进程存活校验与空 `status` 防护），并在 `zwrt-olt` 独占光口时跳过冗余 `ubus` 调用，解决 `zwrt-olt` 带起从光猫时界面误显「已停止 / 0 台」的问题。
- **物理网口 WAN 状态与拓扑修复**（致谢 [568379030](https://github.com/568379030) PR `#30`）：关闭内置 PON、使用 2.5G `lan1` 等以太网口作 WAN 时正确识别物理 WAN 口与默认路由出口，总览拓扑显示绿色「WAN 网口 `LAN1` · 已连接」，不再误报「外网未连接 / 等待光路注册」（内置 PON 拨号机型行为不变）。
- **多机型登录页型号动态识别**（致谢 [yxs123321](https://github.com/yxs123321) Discussion `#29`）：未登录态 `/api/healthz` 到达后原地更新登录页机型显示（`G100P-17N6` / `G100P-N3-256M`），不重置已输入账密；同步动态化机身 SVG 标识。
- **内核 ABI 零变动**：沿用 `Linux 7.3.8 r26`，`kmods/v4.0.3` 完整签名同步。

### v4.0.2（`seq=402`）
- **全栈 API 路径统一为 `/api/...`**：前后端移除 `/v2` 前缀（后端保留 `/api/v2/*` 透明兼容）。
- **三项零内核风险深度内存瘦身**（不砍内置功能、不动 DTS/CMA）：
  1. `ferro-ipsec-gw` 切换精简国内域名列表（`3.7 MB → 28.7 KB`，附旧版 overlay 脚本自愈与原列表备份），`dnsmasq` RSS 从 `28.0 MiB` 降至 `2.7 MiB`；
  2. `ferro-apid` 原生双栈 `[::]:80` 托管静态 `.gz` 资源与单连接 SSE，HTTP 态停用 `uhttpd` 与无用 `rpcd`；
  3. 统一 `nf_conntrack_max=32768`，实机 `AnonPages` 降幅 **-77.8%**（`37.6 → 8.3 MiB`），`MemAvailable` 升至 **`~238 MiB`**。
- **全新「可选插件按需开关」面板**：在「系统设置 → 后台服务管理」顶部集中控制 10 项非核心插件（DDNSTO、IPsec/VPN、`ttyd`、SMB、UPnP、DDNS、`usteer`、`zte-fttrd`、`sqm-npu`、`g100s-lowlat`），实时展示运行态与内存占用（MB），`ddnsto` 与 `ttyd` 等默认关闭零常驻。

### v4.0.0 / v4.0.1（`seq=400–401`）
- **纯 Rust 零 LuCI 全栈控制面**：彻底移除 LuCI / iStoreOS / Lua / taskd，采用 Apple 风格轻量原生前端 + 单连接 SSE 推送 + 进程内零 fork 遥测 + 纯事件驱动 `zte-lowlat`，空闲 CPU 压至 `~3%`。
- **完整日常与进阶能力**：
  - 首刷空密码免密直登 + 首次设密弹窗；
  - 完整 23 项 PON 认证配置（含 17N6 `10G-EPON 对称`、LOID、OMCC `0xa0`、ME 332、EPON OAM）、上下行光口激光双开关、一键「路由拨号 ↔ 光猫桥接」切换、PPPoE 真重拨与拨号日志；
  - 顶部「一键满速优化」向导、应用墙按设备归属、Wi-Fi 7 MLO 单卡聚合与 MRU 开关、无头 DDNSTO 4.2.9、硬件加速 strongSwan IPsec 网关、USB/SMB/SMART/文件传输、网页端 APK 软件包管理、手动上传固件刷写与处理器调频；
  - 同步上游 `fxfall/ZWRT` `zte-fttrd r15`（含 `UX3326.ini` 兜底与 ME 257 修复）、`zte-iptv-omcproxy r6` 及 Wi-Fi BA Reorder 对齐补丁。

<details>
<summary>历史 v3.x 更新摘要（v3.0.3 – v3.3.1）</summary>

- **v3.3.1（LuCI 传统版最终归档）**：修复 3.3.0 下联 FTTR sysfs 路径、激光句柄保持与 `fttr_enable` 门控；新增 CO-RE eBPF/BTF/kprobes 与 `kmod-sched-bpf` / `kmod-netlink-diag` / `kmod-xdp-sockets-diag`；同步上游 Wi-Fi WOE 控制面原地无断流更新。
- **v3.3.0**：修复下联 FTTR 光口（`fttr0`）硬件转发解标与 GEM 通道偏移。
- **v3.2.2**：缩短下联 GPON 从猫离线识别时间；规范网桥与光口默认 MAC / 克隆 MAC；256M 过渡镜像增加禾扬只读识别。
- **v3.2.1 / v3.2.0**：保留配置升级时钟保护；下联从猫热接入发现；IPTV 组播规则与 IPv6 恢复优化。
- **v3.1.10 – v3.1.0**：修复 `zte-fttrd` UX3326S 5744B 标定；修复 G100S SFP/RJ45 `P1_2`/`P1_1` 通道与 1G/2.5G 主机模式；镜像内置 strongSwan + jq；内置 `zte-meshd`；升级自动保留并重装用户 overlay APK 包；修复 `jffs2reset` 恢复出厂。
- **v3.0.5 – v3.0.3**：移除已证伪 `se-ddr` 回收 32 MiB 物理内存；三板 `transit.itb` 内置 OTA 公钥；迁移脚本新增 `--auto` 模式；`ota.heroicus.cn` 镜像加速。

</details>

### 同布局升级

已是单 UBI 分区布局的 `v2.2.x` / `v3.x` / `v4.0.x` 设备可直接在线 OTA 升级至 **`v4.0.4`**（`4.0.x` 在 **「系统设置 → 常规与固件」** 检查更新或手动上传对应板型 `.bin`；`3.x` 在 LuCI 首页 OTA 或固件升级页上传 `.bin`）。升级前建议先导出配置备份，并核对同板型 `.bin` 的 [SHA-256][sums]。

---

## 开源源码核心目录与文档索引

| 主题 | 源码与文档 |
| --- | --- |
| 新手与排障 | **[常见问题与排障速查](docs/FAQ_TROUBLESHOOTING_ZH.md)** · [512M 安装与升级指南](docs/INSTALL_GUIDE_ZH.md) · [256M 移植指南](docs/G100P_256M_PORT_ZH.md) · **[内置硬件加速 IPsec 网关教程](docs/IPSEC_SEC_OFFLOAD_GUIDE_ZH.md)** |
| 平台与硬件 | [设备树与内核](target/linux/zte/) · [硬件档案](docs/HARDWARE_ROADMAP_ZH.md) · [01 NPU、流控与调频](docs/architecture/01-zx279133-npu-sqm-cpufreq.md) · [IPsec SEC 硬件加速指南](docs/IPSEC_SEC_OFFLOAD_GUIDE_ZH.md) |
| 无线与漫游 | [mt76 驱动](package/kernel/mt76/) · [Wi-Fi 7 开关](docs/WIFI7_SWITCHES_ZH.md) · [MLO 与 Mesh](docs/WIFI7_MLO_MESH_GUIDE_ZH.md) · [无线实测](docs/G100_WIFI_VALIDATION_ZH.md) · [02 无线卸载](docs/architecture/02-mt7993-woe-ps-and-wifi7-mlo.md) · [04 FTTR 漫游](docs/architecture/04-fttr-roaming.md) |
| 光口与控制面 | [Rust 核心 (`ferro-apid` / `zte-core`)](package/zte/zte-rs/) · [原生前端 (`ferro-web`)](package/zte/ferro-web/) · [光猫功能验证](docs/PON_VALIDATION_ZH.md) · [03 Mini-OLT 与 10G-EPON](docs/architecture/03-zx279201-miniolt-and-10gepon.md) · [05 历史 LuCI 入口](docs/architecture/05-luci-single-entry-and-quickstart-card.md) · [09 多拨与页面审计](docs/architecture/09-multidial-and-ui-audit-zh.md) · [10 FTTR 发布报告](docs/architecture/10-fttr-zx279201-gm232-release-zh.md) · [11 上行 BWmap 授权](docs/architecture/11-upstream-bwmap-grant-and-rc-verification-zh.md) · [12 历史前端/rpcd Review](docs/architecture/12-frontend-rpcd-release-review-zh.md) |
| 升级与架构 | [07 OTA 接口](docs/architecture/07-zte-ota-api.md) · [08 升级、签名与遥测](docs/architecture/08-upgrade-and-telemetry-contracts.md) · [升级保留用户插件](docs/architecture/15-user-packages-preserve-zh.md) · [补丁与软件包索引](docs/architecture/PATCH-INDEX.md) |
| 开发与验证 | [构建与迁移工具](tools/g100s-17n3/) · [自动化测试](tests/) · [3.1.0 独立审计报告](docs/architecture/13-3.1.0-audit-zh.md) · [社区技术文章](docs/COMMUNITY-POST.md) |

<details>
<summary>历史发版 Runbook 归档（v3.1.0 – v3.1.10）</summary>

- [FerroOS 3.1.10](docs/RELEASE_3.1.10_RUNBOOK_ZH.md) · [3.1.9](docs/RELEASE_3.1.9_RUNBOOK_ZH.md) · [3.1.8](docs/RELEASE_3.1.8_RUNBOOK_ZH.md) · [3.1.7](docs/RELEASE_3.1.7_RUNBOOK_ZH.md) · [3.1.6](docs/RELEASE_3.1.6_RUNBOOK_ZH.md) · [3.1.5](docs/RELEASE_3.1.5_RUNBOOK_ZH.md) · [3.1.4](docs/RELEASE_3.1.4_RUNBOOK_ZH.md) · [3.1.3](docs/RELEASE_3.1.3_RUNBOOK_ZH.md) · [3.1.2](docs/RELEASE_3.1.2_RUNBOOK_ZH.md) · [3.1.1](docs/RELEASE_3.1.1_RUNBOOK_ZH.md) · [3.1.0](docs/RELEASE_3.1.0_RUNBOOK_ZH.md)

</details>

## 软件源与构建

- **内核模块**：[v4.0.4 签名软件源][kmods] 仅用于匹配的固件构建。旧版设备请保留原软件源，不要混装内核模块。
- **OTA**：[更新清单][ota]与[签名][ota-sig]沿用固定地址（同时提供 `ota.heroicus.cn` 镜像加速）。三种板型共用[构建流程](.github/workflows/build-istoreos-g100s.yml)，分别提供软件包清单：[17N3 512M][n3-512-pkgs] · [17N3 256M][n3-256-pkgs] · [17N6 512M][n6-pkgs]。

项目基于 [OpenWrt](https://openwrt.org/)、[iStoreOS](https://github.com/istoreos/istoreos) 和 [ZWRT](https://github.com/fxfall/ZWRT)。感谢 [Allen-1002](https://github.com/Allen-1002)、[mayipashu](https://github.com/mayipashu)、[568379030](https://github.com/568379030) 等社区贡献者对平台、FTTR、物理 WAN 与 Wi-Fi 转发的贡献。项目按 [GPL-2.0-only](COPYING) 发布，各组件遵循各自许可。

[release]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/tag/v4.0.4
[v331]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/tag/v3.3.1
[sums]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/SHA256SUMS.txt
[n3-512-bin]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-512M-sysupgrade.bin
[n3-512-ram]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-512M-transit.itb
[n3-512-pkgs]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-512M.manifest
[n3-256-bin]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-256M-sysupgrade.bin
[n3-256-ram]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-256M-transit.itb
[n3-256-pkgs]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N3-256M.manifest
[n6-ram]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N6-512M-transit.itb
[n6-bin]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N6-512M-sysupgrade.bin
[n6-pkgs]: https://github.com/Heroicus/ZWRT-G100S-17N3/releases/download/v4.0.4/G100SP-17N6-512M.manifest
[kmods]: https://heroicus.github.io/ZWRT-G100S-17N3/kmods/v4.0.4/packages.adb
[ota]: https://heroicus.github.io/ZWRT-G100S-17N3/ota/latest.json
[ota-sig]: https://heroicus.github.io/ZWRT-G100S-17N3/ota/latest.json.sig
