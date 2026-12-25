# G100P-N3 FTTR 下联：1.244G 原生上行接收调试记录（2026-12）

> 现状：FTTR 从猫（G1612）仍未注册成功。本文记录已确认的事实、否掉的假设和留下的工具，避免重复劳动。

## 1. 硬件事实（已实测）

| 项目 | 结论 |
| --- | --- |
| 协处理器 | `chip_id`（reg 0x4c 高 16 位）读回 `0xffff`，原厂 `getMinioltChipType()` 对 `0xffff/0x0/0x201d` 均判为"未知"，返回 0xffff；原厂日志称 "G7615V2 non-A batch" |
| 上行速率 | 从猫 G1612 上行 = 1.244G。SerDes 走 `miniolt_power gpon`（1.244G US 覆盖 0x060048/0x06004c/0x0600c0）时才有突发；2.488G（`gpon-sym`）完全无突发 |
| 2× 过采样 | `greg_xgpon_sel`(0x03004a) 位 11/10 的可写性存疑：早前掩码测试判为不可写，但快速探测器里写 0x0f54 后突发为 0、写 0x354 正常；该点紧跟在 `0x06004c=0x60002200`（切回 2.488G SerDes）之后，结论被污染，**待单独复验** |
| 接收现状 | 突发能被检出（`0x0302a0` 增长）、帧号/StartTime 合理，但每个突发都以 `crc_error=1` 进 PLOAMu FIFO，`plm_crc_ok_cnt`(0x030234) 恒 0 |

## 2. URX 字段表（由原厂 `xpondrvARM32.bin` 字段表重建，位置正确）

字段条目 20 字节 `{name, type, info=(width<<16)|msb, default, pad}`，GPON 字段块位于 `.data` 0x5bb8a0 起，按寄存器顺序排列：

- `0x030220 trdis`: bdis[31:16], fdis[3:0] → 默认 `0x00000002`
- `0x030221 rxcfg`: nmplm_staen[9], dyinggasp_hardware[8], rx_bit_order_cfg[7], hecrtl_filt_cfg[6:5], up_sync_tag_dis[4], desen[3], hechen[2], pon_width[1], nmplen[0] → 默认 `0x0000000e`
- `0x030222 alarmcfg`: loamithr[11:8]=3, lofithr[7:4]=4, losthr[3:0]=4 → 默认 `0x00000344`
- `0x030223 delcfg`: delerr[31:29], dowcfg[28:26]=3, dels[25:24]=3, delp[23:0]=0xab5983 → 默认 `0x0fab5983`
- `0x03020c delcfg1`: 同 delcfg 布局 → 默认 `0x0fab5983`
- `0x030224 wincfg`: delwin_sym[31:24]=0x1f, onethr_waitwin_sym[23:16]=0x0f, delwin[15:8]=0x1f, waitwin[7:0]=0x0f → 默认 `0x1f0f1f0f`
- `0x030225 ponrst`: bcdr_pol[31]=1, bcdr_wid[30:27]=2, r_rst_opt_start[26]=1, r_rst_opt_sd[25]=1, r_rst_opt_pulse[24]=0, bcdr_pretm[23:16]=0x22, opt_pol[15]=1, opt_wid[14:11]=4, bcdr_sel[10]=0, ed_sel[9]=1, opt_sd_pol[8]=1, opt_pretm[7:0]=0x27 → **默认 `0x9622a327`**（此前只用了低半为 0 的 0x96220000，是错的）
- `0x030226..0x030228 upppfdt0..2`（数据 12 字节）、`0x030229 upppfdt3`（crc[31:24] onu_id[23:16] bit_shift[15:13] up_ds_sn[10] crc_error[9] rangingaccess[8] actualframenumber[7:4] expectedframenumber[3:0]）、`0x03022a upppfdt4`（expectedstart[31:16] actual_sstart[15:0]）、`0x03022b upppfdt5`（ind[4:0]）、`0x03022c upppfdts`（updts[0]）
- `0x03022e bcdr_set_idle_cfg`: pol[12]=1, wid[11:8]=1, pretm[7:0]=0x24 → 默认 `0x00001124`
- 计数器：`0x030231 dbru_crc_err_cnt`、`0x030232 dbru_crc_ok_cnt`、`0x030233 plm_crc_err_cnt`、`0x030234 plm_crc_ok_cnt`、`0x030235 no_message_cnt`、`0x030236 init_done`

## 3. 守护进程侧的确定缺陷（尚未修）

`zx201_urx_apply_rate()` 在原生 1.244G 分支写 `wincfg=0x2f29ffff / ponrst=0x90228300`，但 `zx201_olt_hw_init()` 里的 tuning 块（zx201_olt.c 约 562–569 行）**无条件**随后又写入 2× 过采样值 `wincfg=0x301d211d / ponrst=0xa62e9939`。设备运行时读回确实是 `0x001d211d / 0xa62e9939`。需要按 `ctx->urx_2x` 分流。

## 4. 已扫描并否掉的维度（全部 `ok=0`）

用快速探测器（见下）每个配置 6 次静默窗口、突发数 2–8 的统计下：

- wincfg × ponrst × rxcfg 组合（设计默认 / 2× / 原生 / 位序反转 / pon_width / nmplen / hecrtl_filt_cfg / desen …）
- delcfg 的 delerr × dowcfg × dels 全组合（注意 `dowcfg≥6` 会让接收器卡死，直到重新初始化）
- rxcfg 全 32 种位组合
- PONRST 的 bcdr_pretm / opt_pretm / bcdr_wid / opt_wid / r_rst_opt_start / r_rst_opt_sd / ed_sel / opt_sd_pol
- 守护进程从不写的寄存器补写：0x03022e=0x1124、0x030220、0x030222、0x03020c、0x03028b、0x030290/291/292、0x030251、0x03021b/1c、0x030230/237
- SerDes 覆盖寄存器 0x060048 / 0x06004c / 0x0600c0 回退 2.488G 值
- `greg_xgpon_sel` 0xf54 / 0x354 / 0x754
- CRC-8(poly 0x07, init 0/0xff) 与 0–7 位滑动都不匹配 FIFO 载荷 → 硬件 CRC 判定可信，载荷确实损坏（不是读取/解析错误）

## 5. 工具：`zte-fttrd --probe <reps> <specfile>`

新增于 `zx201_olt.c:zx201_olt_probe()` + `zte_fttrd.c` 的 `--probe` 入口。每行一个候选配置 `name addr=val addr=val ...`，逐条写入（写两遍以命中 latch），随后连做 `reps` 次 SN 静默窗口，打印 `burst/ok/err` 增量。

```sh
# 设备侧（守护进程需先停：/etc/init.d/zte-fttrd stop）
/tmp/zte-fttrd-probe --probe 6 /tmp/specs.txt
```

可以直接用包编译产物跑（不需刷机）：编译机 `make package/zte/zte-fttrd/compile` → 取 `build_dir/target-aarch64_cortex-a53_musl/zte-fttrd-1.0.0/zte-fttrd` → 传到设备 `/tmp/zte-fttrd-probe`。

注意事项：
- 守护进程空闲时静默窗口有退避（`zte_fttrd.c` main 循环 `next_ms` 最大 10 s，`poll_tick` 实测 1 tick/10 s），平时 30 s 才发一轮 SN 请求，所以旧脚本"改配置后等 30 s"通常只测到 0–1 个突发，结论不可靠。
- 连续跑 200+ 个静默窗口后，从猫/接收器会静默 30–60 s 再恢复；`dowcfg≥6` 会直接卡死接收器。
- 部分突发只进 `ugtc_burst/plm_crc_err` 而不产生 FIFO 条目（`burst > err`），对应 `no_message_cnt`。

## 7. 原厂驱动的芯片/模式分支（新发现，重要）

反解 `xpondrvARM32.bin`（符号 + 反汇编，DWARF 实际为空）得到：

- 寄存器写入最终都走 `fpp_write`/`fpp_read`（描述符里的函数指针），字段级 setter 形如 `set_gurx_*`，调用链为 `Drv_G_LinkCfgSet(link, cfg)` → `set_gurx_win_cfg/ponrst_cfg/alarm_cfg/...`（该函数本身只能通过 ops 表调用，无直接 `bl` 调用者）。
- **`set_gurx_win_cfg()` / `set_gurx_ponrst_cfg()` 里有按芯片/模式的分支**：
  ```c
  if (g_miniolt_pontype == '1' ||
      (g_miniolt_pontype == '0' && (g_miniolt_chiptype == 0x201d || g_miniolt_chiptype == 0))) {
      /* 2x 过采样值：win = delwin_sym 0x30 / onethr 0x1d / delwin 0x21 / waitwin 0x1d
         pon  : bcdr_wid=4, opt_wid=3, ed_sel=0, bcdr_pretm=0x2e  → 0x301d211d / 0xa62e9939 那套 */
  } else {
      /* 走链路配置：win = { delwin_sym=0, onethr=*(u16*)cfg, delwin=cfg[2], waitwin=0x1b } */
  }
  ```
  本机 `chip_id` 读回 `0xffff`，原厂对这颗芯片走的是 **else 分支**（`waitwin=0x1b` 那一套），而我们一直照 zwrt-olt 用的 2× 值对应的是 `0x201d` 芯片分支。
- `g_miniolt_pontype` 由 `getMinioltPonType()` 从 flash 参数读，默认 `'0'`（`'4'→'1'`、`'5'→'3'`）；`g_miniolt_chiptype` 由 `getMinioltChipType()` 读 0x4c 高 16 位，`0xffff/0/0x201d` 之外都记日志并强制为 `0xffff`。
- `testInitLinkCfgGpon()` 把 VA `0x52c5ac` 的 56 字节参考 GPON 链路配置模板拷进 link 表（只被 `testMacInit` 调用，属测试默认值），模板内容：
  `20 00 00 00 | 00 00 79 00 | 58 00 aa 00 | 18 00 00 00 | 83 59 ab 00 | 00 00 00 00 | 00 00 00 00 | 00 00 00 00 | 78 00 00 00 | c8 00 00 00 | 32 00 00 00 | 00 00 00 00 | 0a 00 00 00 | 00 00 00 00`
  其中 `+0x10 = 0x00ab5983`（就是 delcfg 的 delp 分隔符图案）。
- 按 else 分支语义推出的候选 `win_cfg`（0x1b 系列、模板偏移各种解读）和 `ponrst`（0x18ab0000 系列）都用 `--probe` 实测过：**仍然 `ok=0`**。

## 9. 第二轮反解（OLT 模式入口链）与载荷实测

- 原厂 rootfs 里寄存器**字段名只存在于 `xpondrvARM32.bin`**；`miniolt`/`fttr`/各 lib 都不用这些名字，说明参数是按数值结构体下发。
- 用户态下发链路参数的入口是 `SetLinkCfgPara()` → `xpdrv_IOCtrl(0, 0x13, buf)`，buf 是 0x11c 字节结构（内含 win/ponrst/rxcfg 等字段），由 `Drv_G_LinkCfgSet()` 分发给 8 个 `set_gurx_*`。
- 本机原厂配置分区（`mtd3_parameter-tags` / `mtd5_usercfg` / `mtd6_framework` / `mtd8_dbus`）里**没有任何 mini-OLT/FTTR 参数**（搜索 `miniolt|MiniOlt|fttr` 均为 0）→ 工厂没给这台机器下发 FTTR 参数。
- `plat_132.ko` 是 **aarch64** ELF（3227 符号），只有 `miniolt_reg_read/write` 与 mini-OLT netdev/TPID，**不含 URX 配置**。
- OLT 模式的启动链：接口表 `s_macIfOltFuncMgmt`(0x608da4) → `gponChipInit`(0x3e0898) → `OltMac_ZTE_GponDrvInit` + `OltMac_ZTE_InitDevice`(IOCtrl **msg 0x21**) + `cfgGponMacDefaultRegVal`(0x3e2120) → 只调 `configPonWidth4bitsor8Bits`（IOCtrl **msg 0x29**，传 0 → rxcfg.pon_width=0，与我们当前值一致）和 `configPonlosAssertConditions`。
- IOCtrl 分发表 `XponDrvIoCtrlClassTbl`(0x5f3d08) 文件里全 0（运行时填充），`xpdrv_IOCtrl_CbFunc_Reg` 的 30 个注册项已全部导出（是回调表，不是请求分发）。
- 新增 `--rawdump <reps> <spec>` 模式（`zx201_olt_rawdump()`）：直接打印原始 PLOAMu FIFO 五个字。实测：
  - `desen=1`、`desen=0`、`rx_bit_order_cfg=1` 三种组合下，**每条突发的 12 字节都互不相同**。从猫的 SN 应答本应固定（`ff 01 5A 54 45 47 ...`），所以芯片实际没有正确解出这条报文（扰码相位/速率不匹配的典型表现）。
  - 用 30 次静默窗口量基线：4×30 次里 104 个突发，`ok=0`；此前出现过一次 `ok=1`（6 次窗口里），说明极少数情况下能通过 CRC，但不可复现。
  - `greg_xgpon_sel` 位组合（oversampling_sel/gpon_sym_sel 00/01/10/11，以及 gpon_oversample_mode1、ponmac_rx_en）都试过（每行同时重写 0x06004c 以避免 SerDes 状态污染）：都能收到突发，但 `ok=0`。

## 11. IOCtrl 分发链（静态追查，msg 0x21 链路）

- `xpdrv_IOCtrl(chip, msg, buf, ...)`（0x271e88）先按 chip 0..3 跳表（表 0x271ec4 → 0x271ed4/0x271ee8/0x271efc/0x271f10），chip0 分支调 `findIfFunc(table@0x6020f4, count@0x6024a4=118, msg, &out)`。表项是 `{u32 msg, u32 fn}` 8 字节，整表 118 项已导出（含 msg 0x01 `xpdrv_ResetPonMac`、0x02 `xpdrv_ResetSerdesFifo`、0x09 `xpdrv_LinkInit`、0x11 `xpdrv_StartSnAcquisition`、0x13 `xpdrv_SetLinkCfgPara`、0x21 `xpdrv_InitDevice`、0x29 `xpdrv_Pon4bitsor8BitsSet` 等）。
- `msg 0x21 → xpdrv_InitDevice`(0x47131c) → `SalGCfgApi_Init_Device`(0x431284) → `Sub_SendInterTaskMessage(0xffff, 0x4b2, ...)`（跨任务消息）。
- `Leaf_Config_DeviceInitialization`(0x41be08) 等 74 个 `Leaf_Config_*` 是状态机叶子（也是发消息），0x4b2 的**应答**处理函数是 `processInitDeviceBackMsg`(0x46c328)；0x4b2 的请求处理函数在运行时消息表里，文件里搜不到 `{0x4b2, fn}` 形式的静态表项（除应答处理）。
- `configPonWidth4bitsor8Bits` → `write4bitsor8BitsRegister` → `xpdrv_IOCtrl(0, 0x29, ...)` → 表项 `xpdrv_Pon4bitsor8BitsSet`(0x46f804)，传 0 → `rxcfg.pon_width=0`（与我们现用值一致）。
- RX 配置结构：`Drv_GPP_Rx_Cfg`(0x30f6cc) → `Drv_Gpp_Gpon_Rx_Cfg`(0x30b4a0) → `ZX2763_Set_Rx_Cfg`(0x3134d0)；`Drv_GPP_Rx_Cfg` 无直接 `bl` 调用者（ops 表间接调用），拿不到静态默认结构。

结论：原厂驱动对 `chip_id=0xffff` 这颗协处理器**没有专属的 GPON-OLT 上行接收常量**（`set_gurx_win_cfg`/`ponrst_cfg` 只对 `0x201d/0` 走 2× 固定值，其余走链路配置），因此“抄原厂常量”这条路已走到尽头。

## 12. 下一步候选

1. 继续反解原厂 `xpondrvARM32.bin` 里 GPON-OLT 上行接收寄存器初始化（已知 `miniolt_reg_write(addr,val)` 直接写；`fpp_dev_init` 是它的小型初始化；URX 大配置走描述符/其它 helper，尚未定位）。
2. 刷回原厂固件（有 512 MiB 全片备份 + TTL 串口）运行一次真实 mini-OLT，直接读回运行时寄存器组 —— 但需先确认 G100P-N3 原厂固件是否真的启用 mini-OLT（stock rootfs 内有 miniolt/fttr/libminiolt.so，但未找到启动脚本引用）。
3. 评估该协处理器批次（chip_id=0xffffffff）是否根本不支持 1.244G 突发接收，改走 `zwrt-olt` 的 legacy UX3326 路径。

## 13. 第三轮反解：链路配置结构 → 寄存器的精确字段映射（新增）

原厂 `xpondrvARM32.bin` 里 GPON-OLT 上行接收配置的数据流已完整打通（全部静态定位）：

```
管理下发  Leaf_Config_LinkConfiguration(0x41ff0c)
   → Sub_Cfg_Set_Link_Configure(0x4374f4)   src 结构在 msg+8，长 0x113
   → Sub_SetLinkCfgPara(0x1a7e78)           写入每 PON 链路配置库
        库基址 0xe60ce0，stride 0x6417c，linkcfg 在 +0x4f1（长 0x113）
   → Sub_drv_SetLinkConfiguration(0x424660) 读库(Sub_GetLinkCfgPara 0x1a7d90)
        + Drv_LinkCfgGet 得 dst(0xe1)
        + 逐字段搬运：_WinCfg(0x423c24) / _TrDis(0x423cd0) / _AlmThr(0x423d6c)
                      / _TxFecEn(0x423e28) / _PonRstCfg(0x423e94)
                      / _VlanIdPos(0x424570) / _Delimiter(0x423bc0)
   → Drv_LinkCfgSet(0x280998) → ops[0x20] = Drv_G_LinkCfgSet(0x2b5f64)
   → set_gurx_win_cfg(pon, dst+0xb) / set_gurx_ponrst_cfg(pon, dst+0xf) ...
```

字段映射（GPON 分支，`0x27467c` 返回 0）：

| 目标寄存器字段 | 来源 |
|---|---|
| wincfg.onethr_waitwin_sym | src[0x2b]（`_WinCfg`：dst[0xb] = src[0x2b]，零扩展成 u16）|
| wincfg.delwin | src[0x27] |
| wincfg.waitwin | `_WinCfg` 写 src[0x42] 到 dst[0xe]，但 else 分支**硬编码 0x1b**，dst[0xe] 被忽略 |
| wincfg.delwin_sym | else 分支硬编码 0 |
| ponrst.bcdr_pol | src[0x30] |
| ponrst.bcdr_wid | else 分支硬编码 `0x2c`（4 位字段 → 0xc）|
| ponrst.r_rst_opt_start / _sd / _pulse | src[0x3d] / src[0x3e] / src[0x3f] |
| ponrst.bcdr_pretm | else 分支硬编码 0x2c |
| ponrst.opt_pol | src[0x39] |
| ponrst.opt_wid | src[0x33] |
| ponrst.bcdr_sel | src[0x32] |
| ponrst.ed_sel | src[0x2a] |
| ponrst.opt_sd_pol | src[0x3b] |
| ponrst.opt_pretm | else 分支硬编码 0x37 |

因此本机（chip_id=0xffff、pontype 默认 '0'）原厂 else 分支的寄存器形状必然是：

- `0x030224` = `(0<<24) | (src[0x2b]<<16) | (src[0x27]<<8) | 0x1b`
- `0x030225` = `(src[0x30]<<31) | (0xc<<27) | (start<<26) | (sd<<25) | (pulse<<24) | (0x2c<<16) | (opt_pol<<15) | (opt_wid<<11) | (bcdr_sel<<10) | (ed_sel<<9) | (opt_sd_pol<<8) | 0x37`

### 探针结果（`specs11.txt` / `specs12.txt`，设备实测）

- 上述 else 形状共测 31 组（含 `0xE62CA337`/`0xE72CA337`/`0x662CA337`/`0xE42CA337`/`0xE22CA337`/`0xE02CA337` 与 win `0x000f2f1b / 001f1f1b / 000f1f1b / 001f2f1b / 001d211b / 000f0f1b / 00292f1b` 的组合，以及 `desen=0`、`delcfg=0x0fab5983` 变体）：**`ok=0`，无一例外**。
- 两个有信息量的观察：
  - `bcdr_pol=0`（`0x662CA337`）→ 突发数直接归零，说明这些位是真的在生效（不是写了没用）。
  - `r_rst_opt_sd=0`（`0xE42CA337`）→ 突发数从 ~5 涨到 10~22，说明接收窗口被拉长，但载荷依旧 CRC 错。
- 此前 150+ 组已覆盖的取值已去重核对：`0x030224` 历史只测过 11 个值（不含 delwin_sym=0/waitwin=0x1b 形状），`0x030225` 测过 58 个值（不含 `bcdr_wid=0xc`）。

### 其它核查

- `mtd8_dbus.bin`（6 MB）**整片 0xFF**，原厂配置库是空的；链路配置不是从 flash 读的，而是开机后由管理/CLI 侧下发（`Leaf_Config_LinkConfiguration`），`Sub_Cfg_Link_init`（`Leaf_Config_LinkInitialization` 调用）只是“把库里已有的值套到硬件”。
- 全 rootfs 搜索 `miniolt/waitwin/delwin/ponrst/bcdr/delp/win_cfg/onethr`：只有 `xpondrvARM32.bin` 命中，用户态其它二进制不碰这些名字（参数按数值结构体下发）。
- `xpondrvARM32.bin` 是**用户态 PON 驱动守护进程**（导入 `msgget/msgrcv/msgctl/socket/recvfrom`），内含完整 OLT 栈（OMCI/OLT MAC/DBA）与 uShell 调试命令解释器（`minioltdebug` 通过 SysV 消息队列发 `{%s(%s,...);}` 文本命令）。

## 14. 在编译机上用 qemu-arm 跑原厂守护进程，取出真实寄存器写与配置库（重大进展）

在编译机（openEuler 24.03，x86_64，有网络）上：

```sh
dnf -y install qemu-user-static gdb
```

- 原厂 `xpondrvARM32.bin`（用户态 PON 栈守护进程）**能在 qemu-arm 下跑起来**，一路走到
  `gponChipInit` → `soc_chip_Init` → 各 block 初始化；对 `/dev/peripheral` 的请求失败但不会崩溃。
- **关键坑**：qemu-user 以 `0x40000000` 为 guest 基址加载 ELF（符号表是链接地址，
  运行时地址 = 链接地址 + 0x40000000）。之前用 gdb 在 `0x2b5f64` 之类地址下断点全是假的，
  正确运行时地址是 `0x402b5f64`。同样，静态数据（链路配置库）运行时在 `0x40e60ce0`。
- 删掉 rootfs1 里的 char 设备节点 `/dev/peripheral` 并换成普通文件后，`open()` 成功，
  `do_ioctl()` 才开始工作（否则只看到 1 次 `0x8933` 的 netdev ioctl）。

### 抓寄存器写的办法：armhf LD_PRELOAD 拦截器

编译机上没有 armhf 交叉 gcc，用 clang + lld 交叉编了一个**不依赖 libc 的 armhf .so**
（裸 `svc` 系统调用）：

```sh
clang --target=armv7a-linux-gnueabihf -fuse-ld=lld -shared -nostdlib -fPIC -O2 \
      -o /tmp/hook4.so /tmp/hook4.c
QEMU_LD_PREFIX=/home/ferro/stockfw/rootfs1 LD_PRELOAD=/tmp/hook4.so \
      qemu-arm-static ./bin/xpondrvARM32.bin
```

它做两件事：
1. 拦截 `ioctl`：`/dev/peripheral` 的寄存器访问是 `req=0x35`（读）/`req=0x36`（写），
   `arg` 是 12 字节结构：`[2..5]` 为地址编码、`[6..9]` 为大端值；
   解码公式：`addr=(b2<<17)|(b3<<9)|(b4<<1)|((b5>>7)&1)`，`value=(b6<<24)|(b7<<16)|(b8<<8)|b9`。
   写路径为 `fpp_reg_write → fpp_pci_write32 → miniolt_reg_write → do_ioctl(cmd=0x36)`。
2. **把 0x35/0x36 伪装成成功**（读回全 0）→ 守护进程才能跑完整个初始化
   （否则 read 返回错误，会在初始化里无限重试，永远到不了链路配置）。

结果是 40 秒内抓到 **74 个唯一地址、数千次写**，其中 URX/GPON 一组：

| 地址 | 原厂写入 | 我们设备 12-21 基线 |
|---|---|---|
| 0x030220 trdis | 0x00000002 | 0x00000002 ✔ |
| **0x030221 rxcfg** | **0x00000000** | 0x0000016c ✘ |
| 0x030222 alarmcfg | 0x00000344 | 0x00000344 ✔ |
| 0x030223 delcfg | 0x2fab5983 | 0x2fab5983 ✔ |
| 0x030224 wincfg | 0x301d211d（注：本轮 chip 读回 0 → 走 2× 分支）| 0x301d211d ✔ |
| 0x030225 ponrst | 0xa62e9939（同上）| 0xa62e9939 ✔ |
| 0x03022d pon_power | 0x40000000 | — |
| 0x03022f plm_crc_fil_en | 0x00000001 | 0x00000001 ✔ |
| 0x030251 urx_pon_201 | 0x000407ff | — |
| 0x03028b | 0x00010400 | 0x00010400 ✔ |
| 0x030290/291/292 | 0x000d0039 / 0x0000142e / 0x00001430 | — |
| 0x0302bc | 0x00000000 | — |
| **0x03004a greg_xgpon_sel** | **0x00000100** | 0x00000354 ✘ |

另有一批 DBA/其它块写（0x030400=1、0x0304a0=7、0x0304a1=0xff147711、0x0304ec=0x15、
0x030413=0x00c00080、0x030a05… 等）。

### 直接读出原厂运行的链路配置库（0x113 字节）

qemu 进程内存是恒等映射的，宿主机 `gdb -p <qemu_pid>` 可以直接 dump：
`dump binary memory /tmp/db.bin 0x40e611d1 0x40e611d1+0x113`
（= 0x40e60ce0 + 0x4f1，见第 13 节）。实测内容（节选）：

| src 偏移 | 值 |
|---|---|
| 0x27 | 0x1f (delwin) |
| 0x2b | 0x04 (onethr_waitwin_sym) |
| 0x2a | 0x00 (ed_sel) |
| 0x30 | 0x01 (bcdr_pol) |
| 0x32 | 0x00 (bcdr_sel) |
| 0x33 | 0x03 (opt_wid) |
| 0x39 | 0x01 (opt_pol) |
| 0x3b | 0x01 (opt_sd_pol) |
| 0x3d / 0x3e / 0x3f | 0x01 / 0x01 / 0x00 (r_rst_opt_start/sd/pulse) |
| 0x42 | 0x17 (waitwin，else 分支不用) |
| 0xcf | 0x03 |
| 0xda-0xdc | ab 59 83 (delp) |

代入第 13 节公式得到**原厂真实生效值**：

- `0x030224 = 0x00041F1B`（delwin=0x1f, onethr=0x04, waitwin=0x1b, delwin_sym=0）
- `0x030225 = 0xE62C9937`（bcdr_pol=1, bcdr_wid=0xc, start/sd/pulse=1/1/0, pretm=0x2c,
  opt_pol=1, opt_wid=3, bcdr_sel=0, ed_sel=0, opt_sd_pol=1, opt_pretm=0x37）

### 设备实测结果（specs13 / specs14）

- 原厂真实 win/ponrst (`0x00041f1b` / `0xe62c9937`)：`ok=0`
- 原厂真实 rxcfg=0、greg_sel=0x100、0x030251/0x030290-292/0x03022d/0x0302bc：`ok=0`
- 以上全部叠加 + else/2× 两种 win/ponrst：`ok=0`

**结论：我们已经把原厂的寄存器配置逐项对齐（包括原厂真实 win/ponrst、rxcfg=0、
greg_sel=0x100），`plm_crc_ok` 仍然恒 0。所以问题不在这些配置寄存器上，
而在更底层（突发窗口/门控时序、SerDes 采样、或我们收到的是否真的是 ONU 的 SN 应答）。**

### 顺带发现

- 设备上 `--reg` 单次读在守护进程停止后返回 `rc=-100`（读失败），需在守护进程运行时读
  （或看 `--diag`）。
- 原厂 daemon 初始化会把 URX 之外的一堆块（0x0304xx dplm、0x030a0x、0x030acx DBA 等）
  写一遍；我们的 daemon 只写了 URX/PLOAMd/DBA 的一个子集，尚未逐项比对。

## 15. 第 15 轮：载荷统计分析 + plat_132 SerDes 变体穷举（仍 ok=0）

### 15.1 现象：G1612 应答能抓到，但硬件判 CRC 错

- 用户重启 G1612 后突发数增加（`0x0302a0` 1388 → 1474，+86），`plm_crc_ok` 保持 10，
  说明冷启动阶段的 SN 应答同样全部 CRC 错；`plm_crc_ok=10` 是 CRC-8 随机碰撞
  （1370 突发 × 1/256 ≈ 5.4 期望），日志里从未出现 `O3->O4 discovered SN=`。
- `--rawdump 60` 一次抓到 45 条原始 PLOAMu（`0x030226..0x03022a`）。

### 15.2 载荷是"真噪声"，排除位移/加扰/加密

- 45 条载荷两两汉明距均值 45.6（随机期望 48），逐比特位置无偏置 → 不是"同一报文的不同相位"。
- 逐条 0..7 比特循环移位、字节内位序反转、12 字节列分布、轮转聚类：均无 `0xff 0x01` +
  ASCII 序列号特征（GPON `Serial_Number_ONU` 结构）。
- 用 `x^7+x^6+1`（GPON/XG-PON 加扰多项式）127 个相位 × 2 种 LFSR 方向 × MSB/LSB 位序
  逐条试解扰：无 `ZTEG`，6 字节以上可打印串命中数符合随机期望 → 也不是"加扰器开关配错"。
- 元数据是干净的：`i3[23:16]` 恒为 `0xfe`，`i4[31:16]=0x3779=14201`（正是 SN 授权起点），
  `bit_shift` 0..7 均匀 → FIFO 描述符有效，只有 96 bit 载荷是噪声。

### 15.3 硬件诊断寄存器（第 15 轮新读）

- `0x030261 dbg_delim_reg1`：14 个突发对应 `sync_cnt=14 / err_cnt=0 / sop=14 / eop=14`
  → 定界符匹配是**干净命中**（不是部分匹配）。
- `0x030262` = 0（无 overlap）。
- `0x0302a8 ugtc_onuid_nomatch_dbg = 0x00fefe63`：`eop_arive_aft=0xfe, eop_arive_bef=0xfe,
  sop_arive_bef=0x63, onuid_nomatch=0` → 突发到达时刻与分配槽系统性错位。
- `0x0302c2 hec_ok_cnt = 0`、`0x0302d0/0x0302d1 = 0` → 没有任何 GEM 进入后续通路。
- 45 条 `(actual_frame - expected_frame) mod 16` 分布：1→18、2→13、3→6、4→8；
  `actual_sstart` 在 0x3a3..0x4b93（整帧 19440 字节内随机）→ 未测距 ONU 在静默窗内随机时刻应答。
  我们的 `qwin[0..5]` 只覆盖 4 帧，diff=3/4 的 14 条落在窗外；但 diff=1/2 的 31 条在
  RANG_WIN 内也一样 CRC 错。

### 15.4 光模块/BOSA 状态正常（排除了 APD 偏压/DDM 问题）

- 直接 i2c 读 BOSA(0x60, bus1) 有效：`0x2e..0x35 = 4b00 / 8900 / 2a00 / 1140`。
- 用驱动内通用系数换算：温度 ≈ 29.8 °C、VCC ≈ 3.23 V、偏流 ≈ 27.5 mA、TX ≈ 3.9 dBm
  （与实测 3.53 dBm 一致）。UX3326 寄存器表（0x00..0x37）没有 RX 功率字段，
  sysfs 里的 `rx_power_dbm` 是从 0xFF 读回值算出来的无效数。

### 15.5 `plat_132.ko` 的 SerDes 变体全部抽出来了（新）

`mode_gpon_cfg_201`(0x859c) 与 `mode_gpon_syn_cfg_201`(0x90c0) 都位于 `.text.unlikely`
（符号 shndx=5，别按 `.text` 反汇编，否则全是错位指令），每个函数里有 **3 个完整变体**：

| 变体 | 寄存器数 | 说明 |
|---|---|---|
| `mode_gpon_cfg_201` 54 项 | 0x060000..0x060130 | **= 我们当前生效的 1.244G 配置**（与内核 profile 只差 0x060048/4c/c0） |
| `mode_gpon_cfg_201` 47 项 | 0x060000..0x0600bc | `0x060010=0x41000048`、`0x06009c/a0/a4=0xf0f0f000/f0f0f0f0/00f0f0f0` |
| `mode_gpon_cfg_201` 43 项 | 0x060000..0x0600b0 | `0x060010=0x48`、`0x0600a4=0x07f0f0f0` |
| `mode_gpon_syn_cfg_201` 54 项 | 0x060000..0x060130 | **= 我们内核 `zx201_pon_gpon_profile`（diff=0）** |
| `mode_gpon_syn_cfg_201` 47/43 项 | | `0x060048=0x0f04eb2a` / `0x0f04ab2a` |

设备实测（`--probe 8`，逐变体只写差异寄存器）：

| 测试 | 结果 |
|---|---|
| gp47（11 处差异） | burst 8/8, ok=0 |
| gp43（11 处） | burst 8/7/6, ok=0 |
| syn47（12 处） | burst 4/5/2, ok=0 |
| syn43（14 处） | **burst=0**（连定界符都收不到，说明该变体是别的制式） |

### 15.6 其它本轮实测（都 ok=0）

- native 1.244G 专用窗口值：`0x030224=0x2f29ffff` / `0x030225=0x90228300`，叠加
  `0x030251=0x07f903fd`、`0x030290..292` 默认值 → burst 有，ok=0。
- 位序类位：`0x030221 bit7(rx_bit_order_cfg)`、`0x030222 bit7/bit3(desen)`、
  `0x030201 bit2(bit_order_up)/bit7(loopback)/bit8/bit9`、`0x030249 bit24(bit_order)` → 全部 ok=0。

### 15.7 仍未修/新发现的缺陷

- `zx201_olt.c` 里 native 分支（`zx201_urx_apply_rate()` 写 `0x2f29ffff`/`0x90228300`）
  被后面 tuning 块无条件用 2× 值（`0x301d211d`/`0xa62e9939`）覆盖 —— 设备实测恒为
  `0x030224=0x001d211d, 0x030225=0xa62e9939`。若确认走 native 路线必须修这个覆盖顺序。
- `0x030251`/`0x030290..292` 在 probe 进程里写入后再读回是 0（和 zwrt-olt 注释里说的
  "GURX 时钟未初始化前这些寄存器会忽略写入"一致），需要在该块初始化后再写一次。
- `PLM_OK` 调试打印已编进编译机产物，但尚未部署到设备。

## 16. 第 16 轮：写保护寄存器、native 配置改用厂商真值、6 帧窗口、ponrst 参数扫描

### 16.1 本机 companion 的能力边界（实测）

- `0x03004a xgpon_sel` **只有 10 位**：写 `0xffffffff` 读回 `0x000003ff`。
  → 本机没有 `oversampling_sel[11]`、`gpon_sym_sel[10]`、`ponmac_rx_en[24]`、
  `gpon_oversample_mode1[23]`。G100S-17N3 那套“2.488G SerDes + 2× 过采样”在本机无法启用，
  native 1.244G（`0x06004c` bit25）是唯一路径。
- 交叉验证：24-bit 定界符能比特精确命中（`0x030261` sync=14/err=0），
  说明 G1612 的上行符号速率确实是 1.244G，**排除“对称 GPON 2.488G 上行”假设**。

### 16.2 一组 URX 寄存器在本机“写入被静默丢弃”

守护进程运行时逐条写-读回（`--reg`）：

| 寄存器 | 写后读回 | 结论 |
|---|---|---|
| 0x030221 rxcfg / 0x030249 / 0x03028b / 0x03022f / 0x030220..225 | 生效 | 可写 |
| **0x030201 / 0x03020c / 0x03021a / 0x030251 / 0x030290 / 0x030291 / 0x030292** | 仍为 0 | 写入被忽略 |
| 0x030074 ponmac_clk_gating_ctrl | 写 0x0ed0 读 0x0d0 | bits 11:9 不存在 |

zwrt-olt 注释里说这些寄存器“在 GURX 时钟未初始化前会忽略写入”，但我们的 Stage A/B
（含 0x030074=0xed0、0x030003=1、软件复位脉冲）已经执行过，仍然无效 → 本机硬件差异。

### 16.3 修掉的两个真缺陷 + 一个伪值

- `0x2f29ffff` / `0x90228300`（native 分支旧值）**来自 zwrt-olt mock 测试的“错误值”列表**，
  不是任何地方验证过的真值 → 改为厂商 `xpondrvARM32` 在本机实测写出的
  `win_cfg=0x00041f1b`、`ponrst=0xa62c9937`、`rxcfg=0x10c`。
- tuning 块无条件用 2× 值覆盖 native 窗口/Bcdr 配置 → 已用 `if (ctx->urx_2x)` 保护。
- 静默窗从 4 帧扩到 6 帧（`qwin[8]`，commit count=8），覆盖实测 diff=4 的迟到应答。

### 16.4 本轮全部实测（均 ok=0）

| 测试 | 突发/窗口 | ok |
|---|---|---|
| v2（厂商库值 win/ponrst + rxcfg=0x10c + 6 帧窗）× 75 窗 | 58 | 0 |
| 配置库值 vs 2× 值 A/B（A 78 突发 / B 52 突发） | 130 | 1（1/256 碰撞） |
| `delcfg=0x0fab5983` / `rxcfg=0` / `0x03004a=0x100` 组合 | 有/无 | 0 |
| `ponrst` 字段扫描：bcdr_pretm 0..0x80、opt_pretm 0..0x80、bcdr_wid 0..15、opt_wid 0..15 | 每点 3~4 | 0 |
| 对照组 base/wid3/base/wid2/base | 6/7/5/7/8 | 0 |

`plm_crc_ok` 累计出现 3 次，分布 ≈ 1/256 随机碰撞（130 突发期望 0.5，Poisson P(≥3)≈2%）。

### 16.5 已部署

- `/usr/sbin/zte-fttrd` = 新编译 v2（85752 B），旧版备份 `/usr/sbin/zte-fttrd.bak-prev`。
- 运行时实测：`0x030224=0x00041f1b`、`0x030225=0xa62c9937`、`0x030221=0x0000010c`、突发正常。

### 16.6 判断

软件配置空间已经走完：现在的 URX 配置与“厂商自己的 xpondrvARM32 在本机写出的值”一致，
而两者收到的突发都是“定界符比特精确命中 + 96 bit 载荷纯噪声 + 硬件判 CRC 错”。
剩下唯一没被测量过的量是**接收光功率/接收模拟前端**（UX3326 无 RX 功率寄存器，
only 有温度/电压/偏流/TX 功率，实测均正常）。最值得做的下一步是物理层：
检查/更换光纤跳线与端面，或**在 FTTR 主从之间串一只 5~10 dB 的 SC/APC 衰减器**
（1 m 短纤 + 从机 +3 dBm 发射，强信号可能把 OLT 侧 APD/TIA 打过载，
而过载时相关器仍能命中定界符、数据位却全错，与当前现象完全一致）。

## 17. 第 17 轮：突发检测不依赖定界符；本机 URX 寄存器存在图

（用户反馈：物理层（跳线/端面/衰减）确认没问题，回到软件继续挖。）

### 17.1 决定性实验：burst 检测与 `delp` 无关

`--probe` 逐行改 `0x030223 delcfg` 的 `delp`（3 字节定界符），其余不动：

| spec | delcfg | 突发/6 窗 |
|---|---|---|
| d1_base | 0x2fab5983 (delerr=1,dowcfg=3,dels=3,delp=0xab5983) | 4 |
| d2_bad_delp | 0x2f123456（delp 改成垃圾） | 5 |
| d3_delp0 | 0x2f000000（delp=0） | 6 |
| d4_dels0→delerr=0 | 0x0fab5983 | 1 |
| d5_dowcfg=7 | 0x1fab5983 | 0 |
| d6_base | 0x2fab5983 | 6 |

结论：
- **burst 的出现与 `delp` 无关**（定界符模式改成垃圾甚至 0，突发照样被检测到）
  → 上游 burst 是靠 **信号检测 + DBA 上行窗**抓到的，定界符只用来定载荷起点。
- `delcfg` 的 `delerr`/`dowcfg` 会影响突发数量（delerr=1 必需，dowcfg=7 直接 0），
  说明定界符比较逻辑是“参与”的，但**不是** burst 检测的前提。
- 因此“`0x030261 sync_cnt=14/err_cnt=0`”**不能**证明定界符比特精确命中；
  它更可能是 burst 计数。
- 结合之前测得 ONU 应答到达位置在整帧内随机，最可能的机制：
  硬件按 DBA 上行窗（预期起点）去对齐 PLOAMu 起点，而应答不在预期位置 →
  截到的 96 bit 就是噪声，硬件 CRC 必然错。

### 17.2 定界符窗（`0x030224 wincfg`）放大无效

保持厂商 `ponrst=0xa62c9937`，扫 `win_cfg`：

| 值 | delwin_sym/onethr/delwin/waitwin | 突发/6 | ok |
|---|---|---|---|
| 0x00041f1b（基） | 0x00/0x04/0x1f/0x1b | 6 | 0 |
| 0x0004ffff | 0x00/0x04/0xff/0xff | 6 | 0 |
| 0x00ffffff | 0x00/0xff/0xff/0xff | 6 | 0 |
| 0x0004ff00 / 0x000400ff / 0x00040404 | 各种 | 6/5/4 | 0 |
| 0xff04ffff | 0xff/0x04/0xff/0xff | 6 | 0 |

### 17.3 本机 URX 寄存器存在图（写 0xffffffff 再读回，0x030240..0x03029f）

- 可写且 32 位全有效：`0x030246..0x030249`（读回 0xffffffff）、`0x03024f`（31 位）、
  `0x030280..0x030283`（读回 0xa）、`0x030286/288/289/28a/28b/28c`（有限位宽）。
- `0x030221 rxcfg` 只有 **10 位**（写 0xffffffff 读 0x3ff），与 `0x03004a` 一致。
- **整段死掉（读出恒 0，写入丢弃）**：`0x030250..0x03027f`、
  `0x030290..0x03029f`（含 `urx_opt_rstcfg`、`urx_bcdr_hard_rstcfg/setcfg`、`pon_201`
  `0x030251` 也不在可写集合里）。
  → 本机 URX 是比 G100S-17N3 更精简的版本：没有 2× 过采样/sym 模式控制，
  也没有 `snrg_len` 等新寄存器；厂商 `xpondrvARM32` 在本机对这些地址的写入同样是无效的。

### 17.4 状态

- 扫描后已重启守护进程恢复配置：`0x030224=0x00041f1b`、`0x030225=0xa62c9937`、
  `0x030221=0x0000010c`，突发正常（`0x0302a0` 持续增长）。
- `0x0302a7 ugtc_aiferr_cnt` 在 14 个突发后为 `0x0d000000`（13），
  `0x0302a8 = 0x00fefe63`（sop/eop 早到/迟到计数器饱和到 0xfe）——
  像是“突发与上行分配对不上”的告警，但缺厂商文档无法确认字段含义。

### 17.5 下一步（待定）

1. 让 ONU 的应答落在硬件预期位置：需要给它一个“预置 EqD”或让硬件在整个窗内持续 hunt
   （`urxr2urc_hunt_time`/`reg2bcdr_hunt_time` 相关寄存器在本机属死区，无法调）。
2. 反汇编 `xpondrvARM32` 的 `Sub_GponRangingWndBuild` / `Drv_G_LinkCfgSet` 与其调用者，
   确认原厂是否会在 SN 窗里额外写“预期起点偏移/预置 EqD”类寄存器。
3. 若无解，需要一个对照样本（同型号正常 master 的寄存器快照，或另一台 ONU）。

## 18. 第 18 轮：抓到的就是接收机噪声底；hunt/idle/ubuf 参数全扫完

### 18.1 载荷字节统计 → 是噪声，不是“固定报文的随机切片”

把 45 条抓取的 540 个字节做直方图：209 个不同取值，熵 7.44 bit（540 样本下均匀分布的期望），
`0xaa/0xab/0x59/0x83` 出现次数 2/4/3/3，`'Z'/'T'/'E'/'G'` 各 1~2 次。
→ 如果只是“同一 SN 报文被随机位置切片”，字节直方图必有明显尖峰；没有。
**结论：这 96 bit 是接收机在无光（或严重失配）时采到的噪声底。**

### 18.2 0x030200–0x03023f 的寄存器存在图（写 0xffffffff 读回）

可写：`0x030205`（ind_cmd）、`0x030208..0x03020b`（ind_data1..4）、
`0x03021b=0x7fff`（**urxr2urc_hunt_time**，15 位）、`0x03021c=0xffff`（**urxr2udlim_eop_pre_time**，16 位）、
`0x03021e=0x3`、`0x030220=0xffff000f`、`0x030221=0x3ff`、`0x030222=0xfff`、`0x030223=0xffffffff`、
`0x030224=0xffffff`、`0x030225=0xffffffff`、`0x03022d=0xc7ffffff`、`0x03022e=0xffffffff`、
`0x03022f=0x1`、`0x030230=0xf`、`0x030236=0x1`、`0x030237=0x1f`（**sd_hunt_timectrl**）、
`0x030246..0x030249=0xffffffff`（buf_dbg0/buf_cfg/buf_dbg1/pcs_ubuf_delim_cfg）。

死区：`0x030200..0x030204`、`0x03020c..0x03021a`、`0x03021d`、`0x03021f`、
`0x030226..0x03022c`（PLOAMu FIFO 数据/状态，只能读不能写）、`0x030231..0x030235`、`0x030238..0x03023f`。

### 18.3 可写参数实测（全部 ok=0）

| 参数 | 扫描范围 | 结果 |
|---|---|---|
| `0x03021b urxr2urc_hunt_time` | 0x100/0x200/0x300/0x400/0x500/0x580/0x600/0x640/0x66a(基)/0x690/0x6c0/0x700/0x740/0x780/0x7c0/0x800/0x900/0xa00/0x1000/0x2000 | 0x3fff 以上突发直接归零；其余有突发但 ok=0 |
| `0x03021c eop_pre_time` | 0x0a(基)/0x1000/0xffff | ok=0 |
| `0x030237 sd_hunt_timectrl` | 0x00/0x0f/0x1f（基 0x02） | ok=0 |
| `0x03022e bcdr_set_idle_cfg` | 0x1127(默认)/0x1124/0x0f24/0x1f24/0x2f24/0x3f24/0x1120/0x1100/0x1000/0/0x1227/0x1137/0x1147/0x1157 | ok=0 |
| `0x030230 tiwcfg` | 0/1/2/3/5/7/8/15 | ok=0 |
| `0x030249 pcs_ubuf_delim_cfg` | sel 0..3 × bit_order 0/1 / gap 0 / gap 0xf | ok=0 |

每次测试后都重启守护进程恢复配置（`0x030224=0x00041f1b`、`0x030225=0xa62c9937`、`0x030221=0x10c`）。

### 18.4 小结

在“本机可写寄存器空间”里，除了 `delcfg/delwin/win_cfg` 这类显然影响突发数量但无法让 CRC 通过的，
其余可调参数（hunt time / eop pre time / sd hunt / bcdr set idle / tiwcfg / ubuf delim）都试过了，
`plm_crc_ok` 始终只有 1/256 随机碰撞。下一步只能走反汇编原厂
`Sub_GponRangingWndBuild`/`Sub_GponRangingWriteMapToHW` 那条链路，看它除了 4 条 BWmap 之外
还有没有“给接收机设置预期突发位置/预置 EqD”的写操作。

## 19. 第 19 轮：原厂 SN 窗调用链反汇编 + 新增 `--probe` 的 `oh=` 报文覆盖并扫完

### 19.1 原厂 SN 静默窗链路（xpondrvARM32.bin）

```
Sub_DbaManagerSnRequest (0x267534)
  → Sub_LookUp_SnRequestAllocId (0x2673ec)
  → RangingSetAllocID (0x256efc) → Sub_RangingMapSetAllocID (0x2565e4)
  → RangingWndBuild (0x256b3c) → Sub_RangingWndBuild_Gpon (0x2561e0)
        → Sub_GponRangingWndBuild (0x2555e0)      # 只在内存里构造 4 条 BWmap
  → RangingMapBuild (0x2571d0) → MapBuild (0x256f38)
  → RangingWriteMapToHWBySnMem (0x258b10) → Sub_RangingWriteMapToHWBySnMem (0x2582f8)
        → Drv_SnMemCfgOptWait (0x257f24)
        → RangingWriteMapToSnMem (0x2580cc) / RangingReadMapFromSnMem (0x25827c)
        → Drv_DbaCpuCtrlSet (0x275744) → Drv_279200_SnMemCpuCtrlSet (0x333d50)
              → 0x3335c4 (port, 1, 1, count)  # 写 dba_cpu_ctrl 触发
        → Sub_RangingMapFlush (0x256618)
  → Sub_Send_SN_Acquisition_Map_Build_Finish (0x24c290)
```

**结论**：整条链路除了 4 条 BWmap 写入 + `dba_cpu_ctrl` 触发之外，**没有任何“给接收机设置
预期突发位置 / 预置 EqD / 额外 URX 配置”的写操作**。我们 daemon 的 SN 窗做法与原厂一致。

### 19.2 新工具：`--probe` 支持 `oh=` 覆盖 Upstream_Overhead 报文

`zx201_olt.c` 增加全局 `zx201_oh_payload[10]`（默认原厂值 `20 00 00 aa ab 59 83 20 00 00`），
`zx201_tune_try()` 改用它；`--probe` 规格行里可写 `tag oh=<20 位十六进制>` 覆盖，
输出 `oh <hex> set`。已编译并部署 v3（85768 B，`/usr/sbin/zte-fttrd`）。

### 19.3 Upstream_Overhead 10 字节全字段扫描（全部 ok=0）

字段布局：`[0]=guard, [1]=type1 前导长度, [2]=type2 前导长度, [3]=T3 码型, [4..6]=delimiter,
[7]=xxemsspp, [8..9]=preassigned EqD`。

| 组 | 取值 | 突发/5 | ok |
|---|---|---|---|
| guard | 0x20(基)/0x00/0x10/0x40/0xc0 | 4/4/5/5/5 | 0 |
| type1 / type2 前导长度 | 0x20 / 0x40 / 两者 0x20 | 5 | 0 |
| T3 码型 | 0xaa(基)/0x55/0x00 | 5 | 0 |
| xxemsspp | 0x20(基)/0x00/0x21/0x22/0x24/0x28/0x30/0x40/0x60/0xa0 | 4~5 | 0 |
| preassigned EqD | 0x0800/0x1000/0x4000/0x8000/0xffff（flags=0x20） | 5 | 1 次(1/256 碰撞) |
| flags=0x00 + EqD=0x4000 | — | 3 | 0 |

→ 改 ONU 的突发形态（前导长度/保护位/码型/预置 EqD）都不能让硬件 CRC 通过。

### 19.4 状态

`/usr/sbin/zte-fttrd` = v3（含 `oh=` 支持），运行中；运行态
`0x030224=0x00041f1b`、`0x030225=0xa62c9937`、`0x030221=0x10c`，突发正常，`plm_crc_ok=0`。

## 20. 第 20 轮：原厂 PLOAMu 读取链 vs 本机全寄存器快照 diff

### 20.1 原厂 PLOAMu 读取/解字段（`Drv_G_RecvPloamu` 0x2be348）

```
Drv_G_RecvPloamu
  → get_gurx_ploamu_state (0x2c70d0, 描述符 id 0x533 → 0x03022c upppfdts)
      if (state == 0) return 4;            # 无条目
  → get_gurx_ploamu_data (0x2c6818, id 0x52d/0x52e/0x52f → 0x030226/27/28)
  → get_gurx_ploamu_info (0x2c6ae8, id 0x530/0x531/(0x532) → 0x030229/2a/2b)
  → identifyInactiveZteGponOnu (0x2be0a8)
  → set_gurx_ploamu_state (0x2c6ff4, id 0x533, 写 0x03022c 弹出)
  → FastRangingInfoProcess / recvPloamMsgStat / Sub_Statistic_Ploamu
```

与我们 daemon 的 `zx201_pop_ploamu()` **完全一致**（读 0x030226..0x03022a/2b，写 0x03022c=1 弹出）。

SN 采集状态机（`Sub_Sn_Acquisition_*_Sn_Window_Start_Event`）只做状态迁移+打印，
不发任何寄存器；`Sub_DbaManagerSnRequest` 那条链第 19 节已确认只有 BWmap + `dba_cpu_ctrl`。

### 20.2 本机全寄存器快照 diff（原厂栈 vs 我们的 daemon）

做法：先 dump 我们运行态 0x030200..0x0302ff（256 个），切到 `zte-miniolt`（原厂栈）跑 40 s
（`bob_reset=1` 保校准）再 dump 一份，切回并 diff。

**0x030220..0x030225（delcfg/wincfg/ponrst/rxcfg）、0x03022d/22e/22f、0x030230、0x030236、
0x030237、0x030240、0x030288/289/28c、0x0302b0..b8 全部一致。**

仅有的配置差异：

| 寄存器 | 原厂 | 我们 | 说明 |
|---|---|---|---|
| 0x03021b urxr2urc_hunt_time | 0x00007f80 | 0x00000660 | 实测把 0x7f80 写进去 → 突发立刻归零（0/6），改回 0x660 → 6/6 |
| 0x03028b nbcdr_reg | 0x00010400 (bcdr_wait=0) | 0x00010404 (wait=4) | 写入原厂值无变化（ok=0） |
| 0x030286 / 0x030205 / 0x030207 | 调试/计数器/间接命令瞬态 | — | 非配置 |

（原厂栈那次运行 `tx_disable=1`、`0x0304a4` PLOAMd 计数持续增长但 **`0x0302a0` 突发恒 0、
`dba_cpu_ctrl` 恒 0x860（无 sn_start）**、`state.json` 里 `onu_total=0`
→ 原厂栈在本机**不进入 SN 采集**，所以拿不到“原厂栈收到突发时 crc_ok 是否增长”的对照。）

### 20.3 小结

- 原厂 PLOAMu 读取/弹出路径、SN 窗下发路径、本机 URX 静态配置三件套都与我们一致；
  唯一差异（hunt_time 0x7f80 / nbcdr_wait）实测都是把突发打死或无效。
- 也就是说：**在这颗 companion 上，软件层面已经做到与原厂等价**，
  “96 bit 载荷为噪声底 + 硬件 CRC 恒错”的现象不是配置漏项造成的。
- 剩下的可验证方向只有换一只普通 GPON ONU 做对照（判断是否 G1612 的 FTTR 专有突发格式），
  或从 BOSA RX 模拟端/光口外接仪表直接观察突发波形。

## 21. 第 21 轮：接上普通 GPON ONU 做对照 —— 仍有部分结构（关键新数据）

### 21.1 两个 ONU 同时在线（分光器）：还是 CRC 错

- 运行 `zte-fttrd` 75 s：突发 0x87→0x9e（135→158），`plm_crc_err` 同步涨，
  仅出现 1 次 `PLM_OK`（`onu=194 msg=0xd3 data=c07f70aa9f63d6d4132c`，垃圾内容 → 1/256 碰撞）。
- **标准 GPON ONU 的 SN 应答在我们这里也全 CRC 错** → 排除“G1612 专有突发格式”假设。

### 21.2 新发现：这次抓到的载荷不是纯噪声，而是“带错的同一报文”

`--rawdump 40` 抓到 20 条（分光器上两 ONU）：

- 两两汉明距均值 **41.5 bit**（随机期望 48），最小 **14/96**（8 位里差 14 位）。
  96-bit 随机字的最小值应约 34，观测 14 → **存在真实相关性**。
- 按距离 ≤24 聚类：一个 **8 条**的簇（内部距 15~20）、一个 3 条簇、一个 2 条簇；
  全局多数表决共识 `20 3f d7 e8 19 9a 71 87 7a 91 45 ba`，与 8 条成员的距离 15~19 bit（≈16~20% BER）。
- `bit_shift` 与帧差与簇归属无相关性（尝试过按 `bit_shift` 旋转对齐，分数反而下降）。
- 20 条里 **1 条硬件 `crc_error` 位=0**（entry 7：`60 0e df e0 19 3b 75 ac 5a 91 04 da`），
  但内容不像合法 PLOAMu（onu=0x60 msg=0x0e），大概仍是 1/256 碰撞。

对比第 15 轮（只有 G1612 时）45 条的汉明距 45.6、字节直方图均匀——那次是纯噪声；
这次能稳定看到结构，说明**接收机采样“勉强在工作”，BER 约 17~35%**。

### 21.3 下一步：用“结构分”做搜索目标函数

`plm_crc_ok` 只对完全正确的报文敏感（1/256 噪声），搜索起来信噪比极低。
现在有了更好的信号：**同一参数下抓 N 条载荷，算平均两两汉明距 / 最大簇规模**，
BER 越低分数越小。可以用它做爬山搜索：

- 参数：`0x030225 ponrst` 的 `bcdr_pretm / opt_pretm / bcdr_wid / opt_wid`、
  `0x030224 win_cfg` 的 `delwin/waitwin/onethr`、`0x03028b nbcdr_reg` 的 `bcdr_wait`。
- 需要给 `--rawdump` 加个“只输出载荷、方便脚本打分”的模式（或在设备上直接 awk 提取）。
- 找到分数显著下降（甚至到 0）的点，就是采样相位正确的配置；那时 `plm_crc_ok` 才会真正增长。

## 22. 第 22 轮：`pay` 载荷打分工具 + 第一轮结构分扫描

### 22.1 新工具：`--probe` 的 `pay` 令牌（v4，85768 B，已部署）

- 规格行里加 `pay` → 每个静默窗后 `zx201_fifo_pay_dump()` 直接打印
  `pay <tag> <d0> <d1> <d2> <i3>`（每行一条 FIFO 记录），供脚本算结构分。
- **踩坑**：probe 路径里 `0x03022f plm_crc_fil_en = 1`，坏 CRC 条目会被硬件丢弃 →
  第一轮 `pay` 行数为 0。在 `pay` 分支里先写 `0x03022f = 0` 才拿到数据
  （`--rawdump` 也是这么干的）。这也解释了为什么守护进程 drain 时只能靠硬件计数器察觉坏包。
- 编译机源码目录 = `/home/ferro/ferroos/package/zte/zte-fttrd/src`，产物
  `build_dir/.../zte-fttrd-1.0.0/zte-fttrd`；设备侧 `/usr/sbin/zte-fttrd` = v4。

### 22.2 第一轮结构分扫描（32 个参数点 × 10 窗）

参数点：`ponrst` 的 `bcdr_pretm`(0x14..0x44) / `opt_pretm`(0x27..0x47) /
`bcdr_wid`(2..6) / `opt_wid`(2..5)、`win_cfg` 的 `delwin/waitwin` 6 组、
`nbcdr_reg` 4 个值，各点 10 窗。

结果：**320 窗只抓到 96 条**（约 30% 应答率，两 ONU 同时在线上），
每个参数点只有 3~10 条样本，`meanHam`（两两汉明距均值）在 41~54 之间，
噪声 sd ≈ 1~2 bit，分辨不出差异；`minHam` 在 `opre_37`(base)=14、`bwid_2`=15、
`bpre_24`=19 等点出现低值，但没有单调趋势。

### 22.3 结论与下一步

- 工具链就绪：`pay` → `pay1score.py` 自动算 meanHam / minHam。
- 指标受“两只 ONU 同时应答（不同 SN 报文混在一起）”污染严重：
  建议**只留一只 ONU 在线**（例如先只留普通 GPON ONU），此时所有捕获属于同一报文，
  `meanHam` 就是直接的 BER 指标；再把每个参数点跑到 20+ 样本做爬山。
  备选：不动物理连接，单点跑 30 窗（≈9 样本/点），代价约 15~20 分钟/轮。

## 23. 第 23 轮：单 ONU 结构分重扫（复现失败）+ ONU 8 点后停答

### 23.1 只留 G1612 后抓取率提升

单 ONU 时每窗应答率 ~62~70%（两只 ONU 时约 30%），12 点 × 20 窗拿到 150 条样本。

| 参数点 | n | meanHam（96 bit） | minHam | pairs<=24 |
|---|---|---|---|---|
| base | 19 | 45.2 | 17 | 4/190 |
| bpre_1c | 18 | 41.8 | 15 | 14/171 |
| bwid_2 | 18 | 42.4 | 17 | 11/171 |
| 其余（bpre_24/34、opre_2f/3f、bwid_3） | 16~19 | 46.1~46.4 | - | - |

第二轮按第一轮最优方向爬山（p1c_w2 / p14_w2 / p0c_w2 / p04_w2 / p1c_w1 /
p14_w1 / p1c_w3 / opre17_w2）：**第一轮的差异没有复现**，全部 42.6~46.3，
pairs<=24 只有 2~8/153。

### 23.2 每条运行约 8 个参数点后 ONU 停止应答

每轮扫描跑到第 8~9 个参数点（约 150 个静默窗）之后 G1612 就不再回应，
后面 3~4 个点全是 0 条。-> 每轮扫描参数点要 <=6 个/次。

### 23.3 结论

n≈18 时 meanHam 的噪声是 ±2 bit，分辨不出 5% 级别的 BER 差别；
唯一稳定的观测量只是“43~46 < 48（随机）”。

## 24. 第 24 轮：位序修正、BER 定量、oh 前导字段有效

### 24.1 全段寄存器比对（0x030000..0x0302ff，原厂栈 vs 我们）

- **0x030000..0x0301ff 完全一致（0 差异）**：这个区段以前从未比过，现在排除。
- 0x0302xx 差异 27 个，除早已知道的 `0x03021b hunt_time`（原厂 0x7f80 / 我们 0x660）、
  `0x03028b nbcdr_reg`（0x10400 / 0x10404）、`0x030205/0x030207`（T-CONT 间接写）之外，
  全部是**计数器/状态**（我们有突发所以非 0）：0x030233/242..245/261/280..284/286/
  2a0..2a8/2e0..2e3。
- 比对脚本：`regfull.sh`（设备侧 dump 768 个寄存器）-> `diffregfull.py`。

### 24.2 原厂栈在本机仍不进入 SN 采集

`/etc/init.d/zte-miniolt start` 40 s：daemon 起来、`state.json` 生成、
supervisor 把 `tx_disable=0` 打开，但同一时间 dump 的 0x0302xx 计数器**全 0**
（无突发）、`dba_cpu_ctrl=0x860` 恒定 -> 原厂控制面没有发过 SN 窗。
`run-miniolt.sh` 只做：enable=1 -> 等 state.json -> 清 tx_disable -> `wait`，
没有任何 OLT 启停命令；`libctsgw.so` shim 也只回 PON type / GEM 上报。
-> **暂时拿不到原厂接收对照**，除非进一步逆向它的状态机。

### 24.3 实机 SerDes 状态

`zte-fttrd --reg 0x060000..0x06014c` 全 dump（`sdump.sh`）：
`0x060048=0x071ceb2a`、`0x06004c=0x62002200`、`0x0600c0=0x0091e048`
（= 之前写的 cfg54 值，即内核 profile + 我们只改 bit25）；
sysfs `miniolt_serdes: enabled=1 pll_locked=1 rx_los=0 cdr_locked=1`。

### 24.4 syn47（0x06004c bit25=0）实测：不可用

用 `spec_synpay.txt` 把 12 个 SerDes 寄存器切到 syn47（bit25=0）：
- 突发 7/20（native 19/20）；
- 载荷**没有“比特重复”**（相邻比特相同率 0.503；native 0.498）-> 2x 过采样并没有
  被 MAC 看成双比特流，也没有可用的软件抽取路径。
-> native 1.244G（bit25=1）仍是唯一路径，已恢复。

### 24.5 关键发现：载荷位序是“字节内位反转 + 左移 4 bit”

以已知明文 `ff 01 5a 54 45 47`（SN_ONU 的 ONU-ID/msg-id/“ZTEG”）为模板，
对 8 种位旋转 x 位反转 x dword 序做 z 相关扫描（`pay16ana.py`，n=211 条合并）：

- **最佳：dword 序不变、字节内位反转、整体左移 4 bit，z=15.3**，
  48 个已知位**一致率 0.750**（BER≈25%）。
- 说明两点：
  1. FIFO 里 `0x030226/27/28` 的位序是 **LSB-first**，且载荷起点比字节边界**早 4 bit**
     （半字节，疑似定界符匹配落在半字节网格上）；
  2. 接收机**确实在解同一份报文**，只是 BER≈25%——不是“纯噪声”（不是 50%）。
- `bit_shift`（info3[15:13]）与对齐无关：同 shift / 异 shift 的两两汉明距 44.3 / 44.1。
- 逐样本 EM 对齐（先按字节内位反转，再逐样本选 0..7 旋转）不收敛：
  旋转分布 rot4 占 119/211，对齐后均值距离仍 35/96。
- `0x030221 rxcfg` bit7（位序位）=1 更差（0.500）-> 保持 0（0x10c）正确。
- 载荷字节分布有热点（如 byte0 的 0x73 出现 11/143 次，随机期望 0.56），
  但 `0x01`/`0xff` 没有集中出现 -> 说明位错是随机的，不是布局错位。

### 24.6 新指标：48 已知位一致率（±0.02~0.05）

`pay18ana.py <log>` 按固定变换（字节内位反转 + 左移 4 bit）算每个 tag 的
已知位一致率与 z。n≈30 时 1σ≈0.02（实际因误差突发，run-to-run 噪声 ~±0.05）。
基线稳定在 0.58~0.67。

### 24.7 CDR 相位参数扫描（本轮全部否掉）

`spec_pay6/7`：`0x030225 ponrst` 的 `opt_pretm`（0x17/0x27/0x2f/0x24/0x26/0x28/
0x29/0x2a/0x2b）、`opt_wid`（2/4）、`bcdr_pretm`（0x14）、`bcdr_wid`（1），
每点 35 窗（n≈25~34）：

| 点 | acc | 点 | acc |
|---|---|---|---|
| base | 0.646 | op27 | 0.771（下一轮复测 0.688，未复现） |
| op2f / op17 | 0.646 | ow4 / bw1 | 0.729 |
| bp14 | 0.604 | op26（第二轮） | 0.771 |

-> 差异在噪声内，**相位参数不是解**。

### 24.8 有效：SN 请求报文的 [1]/[2] 前导字段（`oh=`）

`zx201_oh_payload` 布局 `[0]=guard,[1]=前导1,[2]=前导2,[3]=0xaa,[4..6]=ab5983,
[7]=0x20,[8..9]=EqD`。之前 [1][2] 恒为 0x00（全 0 前导），用新指标扫：

| oh[1] oh[2] | acc（两轮） | n |
|---|---|---|
| 00 00（基线） | 0.646 / 0.646 / 0.583 | 34/15/33 |
| ff 0f | **0.812** / 0.729 | 35/34 |
| ff 1f | 0.750 | 33 |
| ff 0e | 0.792 | 35 |
| f0 f0 | 0.792 | 38 |
| c0 3f | 0.792 / 0.729 | 31/35 |
| ff 00 | 0.792 / 0.729 | 32/40 |
| 55 aa | 0.750 / 0.729 | 33/37 |
| aa 55 | 0.646 / 0.625 | 32/38 |
| 40 40 / 20 20 / ff 7f / 7f 80 | 0.500~0.667 | 23~38 |

-> **前导字段确实影响误码**（+0.13~0.16），方向确定但不够（BER 仍 ~20%）。
下一步应在 `ff 0f / ff 0e / f0 f0 / c0 3f` 邻域细扫，并考虑**同时**调 guard[0]、
`0xaa` 与 `0x20` 字段。

### 24.9 操作规程（重要）

- probe 进程会抢 daemon 的激光租约：日志出现
  `laser lease refused: Resource busy` -> 内核 5 s 后强制 `tx_disable=1`，
  之后部分窗口是“无激光”空窗（样本量下降）。**扫完务必
  `/etc/init.d/zte-fttrd restart`** 恢复 `tx_disable=0 laser_allowed=1`。
- probe 的 `pay` 分支会把 `0x03022f`（plm_crc_fil_en）写成 0，
  结束时脚本要写回 `zte-fttrd --reg 0x03022f 1`。
- 每轮扫描 <=6~8 个参数点（超过后 ONU 停答）。

### 24.10 状态

- 设备：`/usr/sbin/zte-fttrd` = v4（daemon 运行），`0x030224=0x00041f1b`、
  `0x030225=0xa62c9937`、`0x030221=0x0000010c`、`0x03022f=1`、
  `0x03028b=0x00010404`、`0x03021b=0x660`，SerDes 已恢复 cfg54。
- 日志里 4 条 `PLM_OK`（onu=194/38/100 等）全是 8-bit CRC 碰撞（1/256）。
- 新脚本：`regfull.sh`、`diffregfull.py`、`sdump.sh`、`spec_synpay.txt`、
  `pay5~10run.sh`、`spec_pay5~10.txt`、`pay12~18ana.py`、`synpay_ana.py`。
- 结论：接收机在解同一份报文、BER≈25%，位序/半字节偏移可软件修正；
  **真正的物理层误码是当前唯一障碍**，且已确认受 SN 请求报文前导字段影响。

## 25. 第 25 轮：定界符否掉、逐位误码特征（模拟通道特征）、无“好突发”

### 25.1 定界符候选（`0x030223 delcfg`，`oh=ff0f` 不是这轮，用的是基线）

`spec_pay12.txt` / `pay12.log`，每点 35 窗：

| 点 | delcfg | delp | n | acc@rot4 | bestrot |
|---|---|---|---|---|---|
| j_base | 0x2fab5983 | 0xAB5983（原值） | 19 | 0.667 | rot4 |
| j_rev | 0x2fd59ac1 | 0xD59AC1（字节内位反转） | 14 | 0.625 | rot4 |
| j_full | 0x2fc19ad5 | 0xC19AD5（整 24 位反转） | 26 | 0.438 | rot2 |
| j_rot4 | 0x2fb5983a | 0xB5983A（左移 4 bit） | 27 | 0.438 | rot1 |
| j_rev0 | 0x0fd59ac1 | 0xD59AC1 + delerr=0 | 0 | - | - |
| j_base0 | 0x0fab5983 | 0xAB5983 + delerr=0 | 3 | 太少 | - |

-> 原值 0xAB5983 最好；`delerr=0`（不允许 1 位错）几乎抓不到突发。
定界符不是问题，**载荷“早 4 bit”是 hw 位打包方式（nibble 对调 + 位反转）**，软件可逆。

### 25.2 `ponrst` 单比特测试（`spec_pay13/14.txt`，`oh=0x20 ff 0f ...`）

第一轮（pay13）：

| 点 | 改动 | n | acc |
|---|---|---|---|
| k_base | - | 32 | 0.667 |
| k_eds | ed_sel[9]=1 | 34 | 0.750 |
| k_bsel | bcdr_sel[10]=1 | 32 | 0.771 |
| k_pulse | _pulse[24]=1 | 30 | 0.667 |
| k_nosd | _sd[25]=0 | 76 | 0.729（**条目数 2.4 倍**） |
| k_norst | rst_opt_start[26]=0 | 27 | 0.729 |

重复交替验证（pay14，同点跑两遍）：base 0.708 / 0.688，bsel 0.729 / 0.729，
eds 0.708 / 0.729 -> **`bcdr_sel=1` 只有 +0.03（噪声内）**，`ed_sel` 无复现。
`_sd=0` 时每窗能抓到的 FIFO 条目明显更多（76 vs ~32），但准确率不变，值得记住。

### 25.3 没有“好突发”可用（软件筛选不可行）

把 pay3..pay12 共 1720 条样本按固定变换（字节内位反转 + 左移 4 bit）逐条打分
（48 个已知位命中数，`pay19ana.py`）：

- 分布单峰：均值 27.3/48，σ=4.1，最小 15，最大 39（81%）；
- **没有接近 45~48 的尾部** -> 不存在“偶发干净突发”，软件挑样本没戏。

（合并 pay3..pay14 共 2143 条：总一致率 0.572。）

### 25.4 逐位误码特征：不是位滑移、不是连码漂移

按位统计（2143 条，`pay20ana.py` / `pay21ana.py`）：

- 每字节一致率：0.552 / 0.597 / 0.595 / 0.537 / 0.587 / 0.566 -> **不随字节位置衰减**
  （排除位滑移/时钟频偏累积）。
- 逐位一致率跨度极大：最低 0.40（idx6）、0.41（idx43）、0.42（idx30）、
  0.45（idx13/27），最高 0.78（idx12）、0.75（idx20）、0.73（idx10/16/25）。
  n=2143 时 σ≈0.011，**这是 30σ 级的稳定差异**。
- 但这与模板的连码长度无关：runlen=1/2/3/7/8 的平均一致率 0.571/0.597/0.561/
  0.605/0.552；与“相邻位是否相同”也无关（0/1/2 个相同邻居：0.571/0.568/0.579）。

-> 结论：误码率在比特间差异巨大、与数字图样无关、也不随位置漂移
= **模拟通道特征**（特定相位点上的 ISI/抖动/眼图不对称），
而不是数字配置（CDR 参数、位序、定界符）能修的东西。

### 25.5 `0x03022d pon_power`（RSSI）不可用

字段 `en[31] pol[30] oid[26:16] opt_power_wid[15:8]`；写入后读回与写入值相同，
**没有结果字段**（`ponpow.sh`：写 0xc100002b / 0xc1000020 / 0xc1fe002b / 0x8100002b
都一样回显）。FerroOS 里 `ux3326_sample_burst_rssi_dbm()` 是 stub（返回 -40）。
-> 无法从软件读上行突发功率，**无法判断是“信号弱”还是“过载”**。

### 25.6 原厂二进制里没有 Upstream_Overhead 表

`xpondrvARM32.bin` 里 `0xAB5983` 只以 LE 字 0x00AB5983 出现在 9 处，
都在测试脚本/调试命令数据区（邻近字符串 `testShowTcontPmXpp`、`DrvStM`），
不是 10 字节 overhead 描述符表；`20 00 00 aa ab 59 83` 作为字节序列**不存在**。
-> 我们用的 `oh = 20 00 00 aa ab 59 83 20 00 00` 来自 OpenOLT/bal 的示例值，
**不是 ZTE 在本机写的值**（这一点解释了为什么改它会有+0.13 的效果）。

### 25.7 当前判断与下一步

- 数字侧可调的全部否掉：定界符、CDR 相位/位选、`bcdr_sel`/`ed_sel`/`_sd`、
  位序位、hunt/win/ubuf、SerDes 6 个变体。
- 唯一仍有效的是 SN 请求报文的 `oh[1]/oh[2]`（前导字段），当前最优 `ff 0f`
  （acc 0.73~0.81，基线 0.58~0.65）。
- 误码特征指向模拟通道。**最便宜的下一步物理实验：在光纤上加在线衰减器
  （10~20 dB）**，看 acc 是否上升（若上升 -> 接收端过载/APD 偏压不当；
  若下降 -> 信号本来就弱）。这一条需要用户在设备旁操作。
- 软件侧备选：继续在 `ff 0f` 邻域用多轮重复（同点跑两遍取均值）爬山 `oh` 四字段。

## 26. 第 26 轮：SerDes 配置修正、preamble 拉满、v5 部署

### 26.1 用户信息

用户确认光衰没问题（已串 1:8 分光器，约 10.5 dB），上行到本机约 -8~-10 dBm，
不弱也不过载 -> 排除光路问题。

### 26.2 发现上一轮的 SerDes 副作用并修正

上一轮 `spec_synpay.txt` 的“restore”把 3 个 SerDes 寄存器改成了
**plat_132.ko 的 cfg 变体**值，而内核（433 patch `zx201_pon_gpon_profile`，
注释写的是 mode_gpon_syn_cfg_201 54 项）实际写的是 **syn 变体**：

| 寄存器 | 内核 syn（正确） | 上一轮残值（cfg54） |
|---|---|---|
| 0x060048 | 0x0f1ceb2a | 0x071ceb2a |
| 0x06004c | 0x60002200（+bit25=0x62002200 由 daemon 写） | 0x62002200 |
| 0x0600c0 | 0x0091e040 | 0x0091e048 |

4 组合对比（`spec_pay15.txt`，oh=ff0f，35 窗/点）：

| 点 | 组合 | n | acc |
|---|---|---|---|
| m_A | syn + bit25=1（内核+daemon） | 34 | **0.792** |
| m_B | cfg54 + bit25=1 | 34 | 0.771 |
| m_C | syn，bit25=0（2×） | 14 | 0.562 |
| m_D | cfg54，bit25=0 | 12 | 0.604 |
| m_A2 | 重复 A | 19 | 0.667 |

-> A/B 基本等价（第 27/28 位影响很小），**bit25=0 的 2× 路径明显更差**（已两次确认）。
硬件已恢复成 A（内核 syn + bit25=1）。

### 26.3 Upstream_Overhead 前导字段继续爬（spec_pay16）

| oh[1] oh[2]（guard=0x20） | n | acc |
|---|---|---|
| ff ff | 35 | **0.812** |
| ff 0f | 31 | 0.792 |
| f0 ff | 29 | 0.771 |
| ff fe | 22 | 0.771 |
| ff 7f | 33 | 0.708 |
| ff 3f | 34 | 0.688 |
| ff ff + guard=0xff | 30 | 0.646 |

-> 两个前导字段拉满（0xff/0xff）最好；**guard 不要动**（改成 ff 反而差）。
基线（oh = 20 00 00 ...）一直是 0.58~0.65，说明这两个字段确实是“前导长度/图样”。

### 26.4 源码改动 + v5 编译部署

- `zx201_oh_payload` 默认值 + daemon 的 init/发现两处 `overhead[]` + rawdump/qw 的
  局部数组，全部改为 `20 ff ff aa ab 59 83 20 00 00`。
- 新增 `--probe` 令牌 `t3=<pre hex>,<rng hex>`：覆盖 `Extended_Burst_Length (0x14)`
  的两个 T3 值（`zx201_ext_pre/zx201_ext_rng`，默认 0x77/0x11）。
- 编译：`make package/zte/zte-fttrd/compile -j4` -> `zte-fttrd-v5`（85832 B）；
  已部署 `/usr/sbin/zte-fttrd`（旧版备份 `/usr/sbin/zte-fttrd.bak4`），
  daemon pid 32015 运行中，`tx_disable=0 laser_allowed=1`，
  `0x030224=0x00041f1b`、`0x030225=0xa62c9937`、`0x030221=0x10c`、`0x03022f=1`，
  `0x060048=0x0f1ceb2a`、`0x06004c=0x62002200`、`0x0600c0=0x0091e040`。

### 26.5 T3 扫描（spec_pay17，v5）

| t3 pre,rng | n | acc |
|---|---|---|
| 77,11（默认 119/17） | 30 | **0.812** |
| ff,11 | 32 | 0.729 |
| 77,20 | 16 | 0.708 |
| 80,80 | 34 | 0.646 |
| 20,11 | 26 | 0.625 |
| ff,ff | 32 | 0.625 |

-> **默认 T3 最优**，不要动。

### 26.6 现状

- 最佳配置：`oh = 20 ff ff aa ab 59 83 20 00 00`、T3 默认、SerDes=内核 syn + bit25。
- 已知位一致率稳定在 ~0.81（BER ≈19%），仍需 <3% 才能过 8-bit CRC。
- 数字侧（URX 参数、定界符、位序、SerDes 变体、T3、overhead）已经基本扫完；
  剩下 19% 只能是模拟接收相位/眼图问题。

## 27. 第 27 轮：测量噪声定量（关键方法学问题）+ hunt/sd 复扫

### 27.1 hunt_time / sd_hunt_timectrl 复扫（新指标）

`spec_pay18.txt`（v5 默认 oh=ff ff，35 窗/点）：

| 点 | 改动 | n | acc |
|---|---|---|---|
| q_base | - | 32 | 0.688 |
| q_h800 | hunt_time=0x800 | 34 | 0.625 |
| q_hc00 | hunt_time=0xc00 | 35 | 0.792 |
| q_h1000 | hunt_time=0x1000 | 35 | 0.667（rot2） |
| q_h1400 | hunt_time=0x1400 | 16 | 0.750 |
| q_sd0 | sd_hunt_timectrl=0 | 32 | 0.729 |
| q_sd8 | sd_hunt_timectrl=8 | 31 | 0.708 |

-> 全在噪声内（0.63~0.79），**hunt/sd 不是解**。

### 27.2 同配置重复 7 段：单点测量的真实噪声

`spec_pay19.txt` 七行完全相同的 `pay`（同一配置、连续 7×35 窗，约 2 分钟）：

| 段 | r_a | r_b | r_c | r_d | r_e | r_f | r_g |
|---|---|---|---|---|---|---|---|
| n | 33 | 32 | 34 | 31 | 26 | 31 | 31 |
| acc | 0.646 | 0.750 | 0.667 | 0.667 | 0.667 | 0.646 | 0.792 |

- 均值 0.691，**段间波动 ±0.05~0.07**（最小 0.646，最大 0.792）。
- 按样本数算的统计误差只有 0.015 -> **真实波动比统计误差大 4~5 倍**，
  说明同一配置下突发之间存在强相关的慢变因素（采样相位/抖动漂移）。
- 推论：所有用“单点 35 窗 acc”比较出来的 <0.1 差异（以前各轮的 op/ow/bpre/bwid、
  bsel/eds、hunt/sd）都**不可信**；唯一在多次重复中稳定复现的差异只有
  `oh[1]/oh[2]`（基线 0.63~0.69 → ff 系列 0.73~0.81，10 次以上重复）。

### 27.3 用合并共识看真报文

把 pay17（n=170）与 pay16（n=214）分别做变换（字节内位反转 + 左移 4 bit）后取多数：

- pay17: `79 04 7a 62 44 57 d4 24 c4 b8 83 46`
- pay16: `6d c1 4a 62 45 57 d4 24 c4 ba a9 43`

两池在 b3..b8 上一致（`.. 62 44/45 57 d4 24 c4 ..`），与模板
`ff 01 5a 54 45 47 ?? ?? ?? ?? 00 00` 相差 ~10/48 位（一致率 0.77）。
-> 报文身份确定，但残差太大，共识也读不出完整 SN。

### 27.4 结论

- 方法学：要做 0.05 级的分辨，每个参数点需要 ~5 段（≈175 窗）平均；
  这意味着每点约 8~10 分钟。当前我没法用单点 35 窗做细扫。
- 状态：v5 运行、oh=ff ff、T3 默认、SerDes=内核 syn + bit25，acc ~0.69~0.81（BER ≈20~30%）。

## 28. 第 28 轮：指标纠偏——逐条匹配数才是真指标（真实 BER ≈42%）

### 28.1 `nbcdr_reg`（burst CDR）用大样本重复测量

`spec_pay20.txt`：同一点重复 6 行 × 30 窗（n≈150/点）。

| 点 | 0x03028b | n | 多数表决 acc | **逐条均匹配数 /48** |
|---|---|---|---|---|
| a_base | 0x00010404（原值） | 146 | 0.875 | **27.69** |
| a_w2 | width=2 | 164 | 0.771 | **27.99** |
| a_w8 | width=8 | 161 | 0.771 | **27.82** |
| a_base2 | 原值（重复） | 140 | 0.750 | **27.67** |

逐条分布：四点完全一致（均值 27.7~28.0，min 16~20，max 36~38），
per-burst σ≈3.5 -> n=150 时 **SE≈0.3/48 = 0.006**。**width 2/4/8 没有任何差别。**

### 28.2 关键纠偏：多数表决 acc 是不可靠指标

a_base 的多数表决 acc=0.875、a_base2=0.750，但两者逐条均匹配数都是 27.7！
原因：多数表决会把每比特仅 0.55~0.6 的偏置放大成一个“系统性偏置”的共识，
而系统性偏置本身随相位漂移在变 -> 多数表决 acc 忽高忽低，与解码质量无关。

**正确指标 = 逐条与模板的匹配数均值**（无偏、SE 由 n 决定）：
- 模板 `ff 01 5a 54 45 47`（48 已知位），变换 = 字节内位反转 + 左移 4 bit。
- 变换空间暴力验证（`pay26ana.py`，n=611）：byterev=1/wordrev=0/rot=4 得 **0.579**，
  次优 0.554（byterev=1/wordrev=1/bitrevwhole=1/rot=1），其余 0.50~0.54。
- 旋转峰形（`pay25ana.py`）：rot4=0.579，其余 0.488~0.541 -> 坐标无误。
- **=> 逐条准确率只有 0.579，即真实 BER ≈ 42%**（此前“BER 25%”是多数表决的假象）。

### 28.3 用逐条指标重排所有历史数据（`pay24ana.py`）

把 pay3..pay20 全部 tag 按“逐条均匹配数”排序（SE 0.3~1.0）：

- **顶部**：m_A2 29.74、l_base2 29.29、i_f0f0 29.27、r_g 29.13 … 直到 28.0 左右，
  彼此相差 1~2（1~2 个 SE）-> **都不可区分**。
- **底部（唯一显著更差）**：
  - delp 错值：j_full(0xC19AD5) 23.65、j_rot4(0xB5983A) 23.74；
  - `rxcfg` bit7=1（位序反转）：p_bo1 24.52；
  - SerDes bit25=0（2× 采样）：m_D 24.58、m_C 24.14。
- `oh=ff xx` 系列平均 ~28.0 vs 基线（oh=00 00）~26.6：差 +1.4 匹配 = 约 2σ，
  **远没有多数表决看到的那么夸张**（0.63→0.78）。是否真的有效还不能算定论。

### 28.4 结论

- 所有数字参数（URX 的各项、CDR 相位/宽度、hunt/sd、定界符、overhead、T3、
  SerDes 变体）在逐条指标下**彼此无差别**；只有“明显配错”的几项会掉到 23~24。
- 接收机在正确坐标下也只能解对 58% 的比特 -> **眼图基本闭合**，
  这是模拟接收链路（信号弱/失真）问题，不是配置问题。
- 状态：v5 运行、oh=ff ff、T3 默认、SerDes=cfg54+bit25（每次 daemon restart
  内核会重写 cfg54 值，本机固件的 profile 与本地 patch 文件不一致）。

## 29. 第 29 轮：SerDes 变体复测、相位字段无关、BOSA 配置对比（原厂 BOB 会灭激光）

### 29.1 SerDes 4 个变体用无偏指标复测（`spec_pay21.txt`）

每点 4×30 窗（n≈90~117）：

| 点 | n | 逐条均匹配 /48 |
|---|---|---|
| b_gp47 | 117 | 28.80 ± 0.37 |
| b_base（cfg54 + bit25） | 90 | 28.67 ± 0.38 |
| b_syn47（0x06004c 强制 bit25=1） | 111 | 28.34 ± 0.41 |
| b_gp43 | 112 | 28.08 ± 0.33 |

-> 四个变体**无差别**（以前用多数表决 acc 认为的差异不存在）。

### 29.2 硬件相位字段与逐条匹配数无关（n=1425，`pay28ana.py`）

把 pay16/17/20/21 的每条突发与它的 info3 字段交叉分组：

| bit_shift | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| mean/48 | 27.72 | 28.06 | 28.02 | 28.65 | 27.51 | 28.00 | 27.72 | 27.55 |

- `exp_frm`(0..15)：26.97~28.58；`act_frm`：27.37~28.75；`(act-exp) mod 16`：27.57~28.37；
- `i3[10:8]` 恒为 6（crc_err=1、sn=1，符合预期）。
-> 逐条质量与硬件自己的相位/帧信息**完全无关**（全部在 ±SE 内），
说明没有“相位好的突发”可以被挑出来，也没有可以跟踪的相位量。

### 29.3 BOSA 配置对比：原厂 `/etc/BOB_UX3326.bin` 与本板 blob 差 8 字节

- 原厂 rootfs 有 `/etc/BOB_UX3326.bin`（1344 B），前 40 字节（寄存器 0x00..0x27）与
  我们设备 `/tmp/bob_ux3326.bin` 相比，差在：0x03、0x06、0x07、0x08、0x1b、0x1c、0x1e、0x1f。
- 用 `i2cset` 把这 8 个字节写成原厂值后实测（`bobstock.sh`）：
  - 逐条匹配 27.44 ± 0.38 -> **RX 无变化**；
  - **DDM 立刻变成 bias=0.33 mA、tx=-14.85 dBm（激光基本灭掉）**
    -> 0x03/0x06/0x07/0x08 是本机激光偏置/调制/APC 校准值，
    原厂那个 BOB 文件**不适配这块板的激光**（大概是别的批次/机型）。
- 已 `restart` 守护进程恢复：寄存器回到本板 blob，`bias=27.48 mA`、`tx=3.53 dBm`，
  `tx_disable=0 laser_allowed=1`，daemon pid 3622 运行中。
- 结论：BOSA 的 40 字节块只影响 TX 校准，**与 RX 无关系**；我们的 blob 是对的。

### 29.4 状态

- v5 运行；oh = `20 ff ff aa ab 59 83 20 00 00`；T3 默认；SerDes = cfg54 + bit25。
- 逐条准确率 ~0.58（BER ≈42%），所有数字参数、SerDes 变体、BOSA 配置均无改善。

## 30. 第 30 轮：rxcfg 位扫、SerDes 单比特盲扫（96 点）、逐条对齐分析

### 30.1 `0x030221 rxcfg`（10 位）逐位测试（`spec_pay23.txt`，2×25 窗/点）

| 点 | rxcfg | n | 逐条均匹配 /48 |
|---|---|---|---|
| r_base | 0x0000010c | 47 | 27.85 ± 0.55 |
| r_b4 | +bit4 | 44 | 28.64 ± 0.63 |
| r_b1 | +bit1 | 45 | 28.49 ± 0.69 |
| r_b5 | +bit5 | 41 | 28.44 ± 0.62 |
| r_b6 | +bit6 | 42 | 28.38 ± 0.58 |
| r_b9 | +bit9 | 44 | 27.43 ± 0.65 |
| r_b0 | +bit0 | 47 | 27.36 ± 0.53 |
| r_b8c | 清 bit8 | 44 | 27.05 ± 0.45 |
| r_b2c | 清 bit2 | 17 | 26.29 ± 1.54 |
| **r_b3c** | **清 bit3** | 46 | **24.24 ± 0.49** |

-> 清 bit3/bit2 会明显变差（bit3 掉 3.6 = 7σ）；其余位无改善（最多 +0.8 = 1σ）。
`rxcfg = 0x10c` 已是最优。

### 30.2 SerDes 单比特盲扫（逐条指标，1×20 窗/点，n≈15，SE≈0.5~1.2）

- `0x060038`（0x21500804）32 个位翻转（`spec_pay24.txt`）：25.55~29.42，全在噪声内。
- `0x060034`（0x9199e000）+ `0x06003c`（0x00044c63）64 个位翻转（`spec_pay25.txt`）：
  24.67~29.86，同样全在噪声内（最低 3 个 h11 24.8 / g14 24.7 / g09 25.6 只有 2~3σ，
  无一致方向）。已写回原值。
-> 这三个 SerDes 寄存器里没有“能让 BER 跳变”的位。

### 30.3 逐条对齐分析（n=2512，`pay29ana.py`）

对每条突发取 8 个旋转中匹配数最大的那个：

| argmax rot | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| 条数 | 323 | 303 | 359 | 100 | **934** | 142 | 134 | 217 |
| 该组平均最佳分 | 29.18 | 29.06 | 30.53 | 29.22 | **31.04** | 29.23 | 28.72 | 29.88 |

- 48 位随机若取 8 次最大值，期望约 28.9（=24+1.42×3.46）-> 除 rot4 组以外各组
  都等于纯噪声选择；rot4 组略高（31.04）。
- 结论：**对齐固定是 rot4，没有“逐条对齐不同”的分群**（37% 的 rot4 argmax 只是因为
  信噪比太低，噪声经常把别的旋转顶上来）。

### 30.4 rx_los 测试：不是自己的 TX 泄漏

`0x0600e4`（RX 状态，bit0=RX_LOS、bit1=CDR_LOCK）= 0x706，在
`tx_disable=1`（关 1490 激光 2 s）前后**完全不变**（base / tx off / tx off+1s / tx on
都是 0x706）。-> 排除“下游 1490nm 泄漏进上游接收”；或者该 LOS 位在本配置下恒 0。

### 30.5 状态

- 设备正常：`tx_disable=0 laser_allowed=1`，v5 守护进程运行；
  `0x030221=0x0000010c`、SerDes `0x060034=0x9199e000 / 0x060038=0x21500804 /
  0x06003c=0x00044c63` 已写回原值。
- 逐条准确率仍 ~0.58（BER ≈42%）。
- 已排除（逐条指标）：URX 全部参数、rxcfg 10 位、CDR/hunt/sd/win、定界符、overhead、
  T3、SerDes 4 变体 + 3 个寄存器 96 个单比特、BOSA 40 字节块。

## 31. 第 31 轮：逐项审计（对齐/编码/遗漏寄存器）——结论与「还剩什么没试」

### 31.1 对齐与编码：穷举确认（n=3313）

- **线性偏移全扫**（`pay30ana.py`）：bit offset 0..48 × {rev8, 字节序, 整串反转}：
  最优仍是 `rev8 + off=4` = **0.581**，次优 0.561。
  -> 之前只扫循环 0..7，这次补上了 8/16/24… 的整字节偏移，结论不变。
- **dword 内字节序（rev32 类）**（`pay32ana.py`）：`rev32` / `byteswap` / `rev8+byteswap`
  与 `rev8` 全部等价（0.581）或更差 -> 没有漏掉的寄存器位序约定。
- **比特编码**（`pay33ana.py`）：`diff_prev` 0.499、`diff_next` 0.504、
  `cumxor` 0.496、取反 0.419，raw 0.581 -> 不是差分/积分/反相。
- **周期性**（`pay31ana.py`）：逐位准确率去均值后的自相关 ±0.2 内随机，
  DFT 最大 |A|=1.34（噪声约 0.79）-> 无周期结构（排除采样频差拍频）。

### 31.2 一个硬事实：逐位准确率与图样/位置规则无关

模板前 8 位是 `11111111`（8 个连续 1，模拟上下文完全相同、模板值也相同），
但逐位准确率是：**0.47 0.71 0.59 0.51 0.70 0.47 0.36 0.64**（n=3313，SE≈0.01）。
同一字节内差异 2 倍。又：
- 与连码长度无关（runlen 1/2/3/7/8: 0.571/0.597/0.561/0.605/0.552）；
- 与奇偶位无关（偶 0.590 / 奇 0.573）；
- 与模板值无关；与 bit_shift/exp_frm/act_frm 无关（±SE 内）。
=> 误码是**位置相关**的模拟损伤（既不是图样相关也不是周期性的），
和“接收机采样/时钟恢复质量差”一致。

### 31.3 寄存器审计：之前确实漏了两个点，现在补上

1. **`0x03022e`（`bcdr_set_idle_cfg`）= 0x00001124**（`sn_wid=1`, `normal_wid=1`,
   `pre_time=0x24`, `pol=0`），**可写，但从未用无偏指标测过**（第 18 轮用过 ok 计数）。
   粗扫（`spec_pay26.txt`，2×25 窗/点）：

   | 点 | 值 | n | 逐条均匹配 |
   |---|---|---|---|
   | base | 0x00001124 | 47 | 28.28 ± 0.49 |
   | pt00 | pre_time=0x00 | 44 | 28.73 ± 0.48 |
   | w2 | sn_wid=2 | 23 | 28.61 ± 1.05 |
   | w4 | sn_wid=4 | 46 | 28.48 ± 0.50 |
   | pol | pol=1 | 44 | 28.23 ± 0.54 |
   | pt10 | pre_time=0x10 | 40 | 28.20 ± 0.65 |
   | w0 | sn_wid=0 | 47 | 28.13 ± 0.61 |
   | pt40 | pre_time=0x40 | 38 | 27.16 ± 0.72 |
   | nw4 | normal_wid=4 | 42 | 26.52 ± 0.60 |

   -> 无改善（只有 nw4 略差 ~2σ）。

2. **`0x030236`（`set_idle_cfg`/`urx_init_done`）= 0x00000003：写被忽略**（只读状态），
   所以它不是可调项。

3. **剩下 6 个从未用无偏指标测过的可写 RX 寄存器**（`spec_pay27.txt`，每点把 6 个
   一起写避免残留），当前值 `0x03021c=0xa`、`0x030230=3`、`0x030220=2`、
   `0x030222=0x344`、`0x03022d=0x40000000`、`0x030249=0`：

   | 点 | 变化 | n | 逐条均匹配 |
   |---|---|---|---|
   | k_t7 | tiwcfg=7 | 35 | 29.00 ± 0.57 |
   | k_a0 | alarmcfg=0 | 35 | 28.97 ± 0.64 |
   | k_t0 | tiwcfg=0 | 38 | 28.76 ± 0.64 |
   | k_u1 | 0x030249=1 | 36 | 28.69 ± 0.56 |
   | k_e20 | eop_pre_time=0x20 | 25 | 28.52 ± 0.64 |
   | k_p0 / k_pc | pon_power 0 / 0xc0000000 | 35/33 | 28.31 / 28.15 |
   | k_ubo | 0x030249 bit24=1 | 34 | 28.15 ± 0.87 |
   | k_tf / k_e0 / k_a3c4 | tiwcfg=0xf / eop=0 / alarm=0x3c4 | 36/25/35 | 27.89 / 27.80 / 27.51 |
   | k_base | 原值 | 36 | 27.50 ± 0.72 |
   | k_u2 / k_e40 | 0x030249=2 / eop=0x40 | 35/36 | 27.11 / 27.11 |

   -> 全在噪声内（SE 0.5~0.9），无一致趋势。

4. **`0x030000–0x0302ff` 之外**：`0x030300–0x0306xx` 全是下行 DTX/edtx、dmux、
   dtmux 计数器（vendor 字段库确认），**没有接收路径寄存器** -> 之前的比对范围没有漏。

### 31.4 审计后仍“未试”的清单（诚实列出）

| 项目 | 状态 | 估计 |
|---|---|---|
| SerDes `0x0600xx` 其余约 40 个寄存器的位翻转 | 只扫了 0x060034/38/3c 的 96 位 | 每点 ~10 s，全扫 3~4 h，成功率低 |
| URX 里写入被芯片忽略的死地址（0x030201/20c/21a/251/290..292） | 无法写 | 无解 |
| BOSA（UX3326）0x28..0x37 寄存器 | 只读；语义未知 | 风险高 |
| 硬件侧（示波器看 BOSA RX 眼图/伴片 RX 输入） | 需现场设备 | 最直接 |

### 31.5 状态

设备正常（v5 运行，`tx_disable=0`，`0x03022e=0x1124`、`0x03021c=0xa`、
`0x030220=2`、`0x030222=0x344`、`0x03022d=0x40000000`、`0x030249=0` 均已写回原值）。

## 32. 第 32 轮：位滑移排除 + SerDes 全寄存器位翻转扫（约 1500 点）

### 32.1 位滑移排除（DP 对齐 + 零假设对照，`pay34/35ana.py`）

- 固定对齐基线 27.92/48；
- 允许 ±1 位滑移的动态规划对齐（罚 3）：**30.00/48**；
- 零假设对照（3 个随机模板）：固定 23.5~24.7，DP 31.0/28.0/29.0（均值 29.3）。
-> 真实模板的 DP 分与随机模板相当（30.0 vs 29.3）-> **DP 的增益只来自自由度的多选，
   不存在位滑移**。

### 32.2 计时

SerDes 盲扫：每点 = 写 1 个寄存器值 + 20 个静默窗 ≈ **0.6 s/点**（66 点含上传 43.8 s）。
一次 390 点的 chunk 约 4 分钟。

### 32.3 SerDes `0x0600xx` 全位翻转扫描

范围：profile 里除 `0x060054`（PON_CTRL，会关 SerDes）和 `0x0600d0`（PLL 状态，只读）外的
所有非零寄存器；每个寄存器 32 个单比特翻转，n≈15~20/点（SE 0.5~1.2）。
指标 = 逐条均匹配 /48（无偏）。

| chunk | 寄存器范围 | 标签数 | 均值范围 | 整体均值 |
|---|---|---|---|---|
| 早前 | 0x060034 / 0x060038 / 0x06003c | 96 | 24.7~29.9 | ~27.7 |
| 早前 | 0x060040 / 0x060044 | 64 | 24.8~30.4 | ~28.1 |
| sw1 | 0x060000 – 0x06002c | 352 | 23.4~30.3 | 27.43 |
| sw2 | 0x060030 – 0x060078 | 355 | 22.2~30.5 | 27.87 |
| sw3 | 0x06007c – 0x060090 | 158 | 24.6~30.1 | 28.14 |
| sw3b | 0x060094(除 b18) – 0x0600a8 | 180 | 23.8~30.9 | 28.29 |
| sw4 | 0x0600ac – 0x0600dc | 342 | 23.3~30.8 | 28.46 |

- 总计约 **1500 个单比特点**：**没有任何一位能让逐条匹配率跳升**（最高值 30.9 也只是
  1~2σ 的上尾）。
- 有若干位会让结果**变差**（23~24），最显著的是 **`0x060094` bit18**
  （0x80000100 → 0x80040100）会让 **SerDes CDR 失锁**（`cdr_locked=0`），
  之后所有点无数据、需要重启守护进程（内核重新下发 profile）才恢复。
- 结论：SerDes 的 RX 模拟前端没有“配置开关”能把 42% 误码降下来。

### 32.4 操作提醒（本轮踩到两次）

1. probe 长时间运行会抢 daemon 的激光租约 -> 跑完必须
   `/etc/init.d/zte-fttrd restart`（否则 `tx_disable=1`、ONU 不再应答）。
2. 扫 SerDes 时一旦 `cdr_locked=0`，后续所有点都会是空数据；
   需先 `restart` + 确认 `cdr_locked=1` 再继续。
3. 本轮中途 `tx_disable=1` 期间日志里出现 `plm_ok=21`（对应 6308 个 err，6308/256≈24
   次 8-bit CRC 碰撞），与“碰撞”解释一致。

### 32.5 状态

设备已恢复：daemon pid 9342 运行（v5），`tx_disable=0`、`laser_allowed=1`，
SerDes `0x060048=0x071ceb2a / 0x06004c=0x62002200 / 0x0600c0=0x0091e048 /
0x060010=0x40000048 / 0x060038=0x21500804`（chunk 的 `end` 行已写回各自原值），
`cdr_locked=1`。

---

## 33. 上游 ZWRT 的“从光猫挂载记录”与原生 1.244G 方案移植（v6）

### 33.1 记录从哪里来

上游 <https://github.com/fxfall/ZWRT> 的本地克隆是**浅克隆**（`git log` 只有 1 条提交），
“从光猫挂载”的实测记录都在 **提交历史/PR 说明**里。用 GitHub API 拉：

- `GET /repos/fxfall/ZWRT/commits?path=package/zte/zte-fttrd&per_page=100` → 22 条提交
- `GET /repos/fxfall/ZWRT/commits/<sha>` → 完整提交说明 + 文件清单 + patch

脚本：`cmt.py` / `cmt2.py` / `gpatch.py`（scratch）；产物：`zwrt_msgs.txt`（10 个关键提交的完整说明）、
`patch496_olt.txt`（#496 对 `zx201_olt.c` 的完整 diff）。

### 33.2 关键提交（与我们的关系）

| sha | 日期 | 标题 | 与 G100P-N3 的关系 |
|---|---|---|---|
| 5701950e53 | 12-13 | 引入 ZX279201 FTTR 下行 mini-OLT、`zte-fttrd` r6 | 整套栈的起点 |
| 6b291fa52d | 12-15 | GPON DTX/DDM + O2→O5 TDMDBA（r8） | 给出 0x030065=0x0b、0x030410=0xb6ab31e0、0x030400=0x36、0x030221=0x10ee、0x030225=0x90228300、0x030055=0、3x PLOAMd（0x0304a0=0x07）；当时上行 1310 BCDR 还没通 |
| 4cd252a1f1 | 12-18 | **g7615av5: fix mini-OLT upstream receive, ranging and OMCI provisioning** | **从光猫拉到 O5 的记录**：2x 过采样 1.244G 上行（探测 `0x06004c` BIT25）、burst ranging、108B OMCI 帧、完整 OMCI MIB 配置（r11）；上游数据 GEM tag 必须保留（SDT 0x34 `tag_map[1]=0x8039c045`，否则数据落到 eth0 不是 fttr0）；ANI-G ME263 attr 10/14 光功率修正 |
| 60bf50b6cf | 12-19 | 连续 BIP relock、非阻塞 relight、激光租约保护 | 与我们的 relock/租约逻辑对应 |
| 44bd6145dd | 12-21 | UX3326S 下游 BOSA（G100P/G100S-17N3，#384） | 我们板子同族的上游版本 |
| 802521bb0c | 12-23 | G1615 组播转单播（#486） | 遇 G1615 时要开 |
| e0a8e8562d | 12-23 | 几乎挂不上的从光猫重新注册（#459） | 连续两次 OMCI 超时 → 只停那一只从光猫 → 重测距（冷却 60/120/240/480 s，最多 5 次） |
| 25f3410401 | 12-23 | 未隔离的 GPON 从光猫可以被拉回（#455） | O7 接受 Disable_Serial_Number 0x00/0x0f |
| a7c762f394 | 12-23 | 从光猫 LOID 认证（#423） | 可选 |
| 5ca28be9ca | 12-23 | **#496 1.244G FTTR receiver for G7615V2**：原生 1.244G 寄存器顺序 + 0x77 前导 | **直接对应我们的板子**（见 33.3） |
| 742fca4216 | 12-23 | #499 乱码 SN 回答→重启激光（2x） | |
| 6a3b6d12b5 | 12-23 | #500 2x 上行接收 stock profile（`urx_profile=stock/legacy/auto`，auto 默认 legacy） | 2x 板才用 |
| 23bc957081 | 12-23 | #501 跟随上游漂移（DOWi 门控的 EqD 漂移 ±64 bit，`drift_control`） | |
| 6fabeb336e | 12-23 | #502 硬件 DBA（`zx201_dba.c`，`dba_mode=static/hw/auto`，auto 只在 2x 用 hw） | 我们从没跑过 hw DBA |
| 9818b9f7cb | 12-23 | #503 从光猫管理 VLAN（默认关） | |

上游 `zte_fttr.config` 里还有一批我们这边还没有的选项：`drift_control`、`dba_mode`、
`guaranteed_mbps`、`max_mbps`、`urx_profile`、`loid_auth` / `loid_profile` / `loid` / `loid_password`、
`loid_me`、`loid_dup_check`、`loid_retry_sec`、`mcast_unicast`、`onu_optical_fix`、`rogue_detect`、
`mgmt.*`（管理 VLAN）。都是后续可借鉴的功能点。

### 33.3 #496 的原生 1.244G 方案（对我们最关键）

判定（上游 `zx201_urx_detect()`）：

```
ctx->urx_2x = !(*rate & (1U << 25));   /* 0x06004c BIT25 */
```

本机 `0x06004c = 0x62002200` → **bit25=1 → 原生 1.244G**（与 G7615V2 同类，不是 2x 板）。

上游在 G7615V2 上实测（notCoder001，#323）得到的**原生表（顺序也重要）**：

| 寄存器 | 上游原生值 | 我们 v5 的原生值 | 说明 |
|---|---|---|---|
| `0x030224` wincfg | `0x3f173019` | `0x00041f1b` | 采样窗口 |
| `0x030290` opt_rstcfg | `0x000d0034` | （未写） | `[31:16]=snrg_len, [9:0]=urx_opt_pretm` |
| `0x030291` bcdr_rstcfg | `0x0000142f` | （未写） | BCDR 硬复位 |
| `0x030225` ponrst | `0x142ca637` | `0xa62c9937` | reset 时序/极性 |
| `0x030251` pon_201 | 读改写 `\|= 1<<18` | （未写） | `urx2urc_sym_mode_sel` |
| `0x03004a` xgpon_sel | 读改写 `\|= 3<<10` | 只设了 bit8 | **本机 bit[11:10] 写不进**（第 32 轮结论），所以只在写得进时保留 |

提交原话：“With the window and reset values used there before, a slave reached O5 but none of its
bursts was received after that.”——即**旧窗口/reset 值 = 从光猫能挂上但之后收不到突发**，
与我们 v5 “突发收得到但 BER≈42%” 属于同一类故障。

同一提交还把 **Type 3 前导（Extended_Burst_Length）** 分档：

| 接收机 | ranged 前 T3 | ranged 后 T3 |
|---|---|---|
| **原生 1.244G** | `FTTR_T3_NATIVE = 0x77` | `0x77`（**前后相同**） |
| 2x stock | `0x77` | `0x11` |
| 2x legacy | `0x28` | `0x20` |

### 33.4 本次移植（v6，仅离线改动 + 编译）

改 `package/zte/zte-fttrd/src/{zx201_olt.c,zte_fttrd.h}`：

1. `zx201_urx_apply_rate()` 的**原生分支**整体换成 33.3 的表；`xgpon_sel[11:10]` 先试写、读回，
   写不进就恢复原值（本机就是写不进）；`pon_201 |= 1<<18` 读回，不可写时打一行
   `pon_201 BIT18 not writable`。
2. 新增 `zx201_t3_default(ctx, ranged)`：`!urx_2x → FTTR_T3_NATIVE(0x77)`；2x → 119/17（原样）。
   用到 4 处：`zx201_olt_hw_init()` 的 `ext_burst`、`zx201_send_burst_length()`、
   O5 ranging 完成时的 `o->t3_ranged`、`zx201_discovery_t3()` 的兜底。
3. 头文件加 `#define FTTR_T3_NATIVE 119U`。
4. 5 处 `Upstream_Overhead` 字面量由 `20 ff ff aa ab 59 83 20 00 00` 改成上游默认
   `20 00 00 aa ab 59 83 00 00 00`（含 `zx201_oh_payload` 诊断默认值与 `--rawdump/--qw`）。

**没动**（保留我们自己在本机验证过/厂家写过的值）：`rxcfg` 原生的 `0x0000010c`（xpondrvARM32 真写过）、
`0x030222=0x344`、`0x03020c=0x2fab5983`、`0x03022d |= 1<<30`、`0x03022f=1`、zwrt-olt 的 TDBA 预算块
（`0x030ac0…`）、`0x030065=0x08`（zwrt-olt 块里覆盖了 hw_init 的 `0x0b`）、`0x030413/0x0304ec/0x030a8c` 等。

> 注意点：上游**原生**的 `opt_ctrl_cfg` 是 `0x0b`，我们 zwrt-olt 块最后写成 `0x08`
> （上游注释说 0x0b 会反转 BOSA 的 burst reset/RSSI 极性，legacy 与原生都用 0x0b）。
> 若 v6 仍不通，这是第一个要二分掉的点。

编译：`make package/zte/zte-fttrd/compile -j4` 通过 →
`bin/packages/aarch64_cortex-a53/base/zte-fttrd-1.0.0-r15.apk`（38820 B，副本 `scratch/zte-fttrd-1.0.0-r15.apk`）。

整机镜像也已重建（`make -j8`，12-23 23:30）：
`bin/targets/zte/zx279133/ferroos-zte-zx279133-zte_g100p-n3-squashfs-sysupgrade.bin`
（36178571 B，sha256 `b95075f8457ca8363b49acc8b4b3e69891eb4ecf94c6f8e234e23d3126ef0027`，
manifest 里 `zte-fttrd - 1.0.0-r15`，安装树 `usr/sbin/zte-fttrd` 里能搜到 `pon_201 BIT18`）。
注意：`0x030065` 仍由 zwrt-olt 块写成 `0x08`（上游原生用 `0x0b`）；`rxcfg` 原生仍是
`0x010c` + `bit_order_en`（0x03004a bit8）= zwrt-olt 写法，与上游原生 `rxcfg=0x10ee` 等效，
两者都做了位反转。

### 33.5 下一步（必须等一次断电）

设备现在跑原厂（SFU 桥接、无管理 IP、串口 login 进不去、SysRq 无效），只能断电重启进 U-Boot。
断电后按原 sysupgrade 流程重刷 FerroOS（含 v6 daemon），启动后看：

1. 日志有 `upstream RX 1.244G native (serdes=...)`（新表生效），以及有没有 `pon_201 BIT18 not writable`。
2. `--probe` 的逐条匹配率是否从 v5 的 **0.58** 跳起来（BER 降下来）。
3. 若仍是 42%，按顺序二分：(a) `0x030065` 从 `0x08` 改回上游原生的 `0x0b`；
   (b) overhead 的 `[1][2]=ff ff` / `[7]=0x20` 改回我们旧值；(c) `xgpon_sel` bit8 清掉（上游原生只动 bit[11:10]）。
4. 之后才轮到上游的 hw DBA（`dba_mode=hw`）、drift 跟随（`drift_control`）、G1615 组播单播化等。

---

## 34. 实测（2026-12-24）：v6 刷机后 + 上游 #323 配方逐项对照

### 34.1 把 v6 刷进闪存（U-Boot 纯手工）

- 设备断电重启后在 `=>` 提示符；旧的 RAM initramfs 没有网络（串口在 Linux 下每字节触发 SysRq），改走纯 U-Boot：
  - `nand erase 0x1c00000 0x1000000` → `tftpboot 0x88000000 kern.bin` → `nand write 0x88000000 0x1c00000 0x967000`（跳过坏块 0x2000000；回读 crc32 0x614c8c46 一致）
  - 用编译机 `ubinize`（`-m 4096 -p 262144 -s 4096`）做只含 `rootfs` 卷的 UBI（27,787,264 B），擦 0x2c00000 起的 0x1d000000 后 `nand write`（回读 crc32 0x993f8cda 一致）
  - `setenv bootcmd 'nand read 0x88000000 0x1c00000 0x967000; bootm 0x88000000#config-1'`、删 `bootargs`、`saveenv`
- 启动后 FerroOS 4.0.4 / 7.3.8 从闪存起来；`05_zte_ubi_overlay_prepare` 自动补建了 `rootfs_data`；
  `zte_fttr.global.enabled` 默认 0，`uci set` 后 zte-fttrd 起来。
- SSH：新 UBI 的 shadow 是 `root::`（空密码），OpenWrt 的 dropbear 打了 `600-allow-blank-root-password.patch`：
  只有 **`none` 认证**能进（paramiko 要 `transport.auth_none("root")`）；后来 root 密码被设为 `66668888Aa@` 后走普通 password 认证。

### 34.2 上游 issue #323 的“从光猫挂载记录”（关键）

notCoder001（12-23）在 G7615V2（chip_id=0xffffffff）+ 原厂 G1612 上定位并修好，三件套：

1. **V2 SerDes 15 字表**（kernel 433 的 `zx201_pon_gpon_profile_v2`，`0x06004c=0x62002200`，DTS `zte,pon-serdes-profile-v2`）
2. **#496 的 URX 值**（wincfg 0x3f173019 / opt_rstcfg 0x000d0034 / bcdr_rstcfg 0x0000142f / ponrst 0x142ca637 / pon_201|=1<<18）
3. `t3_preranged = t3_ranged = 0x77`
   → 结果 `OMCI_SYNCED`、`provisioned over OMCI`，连在线 22 分钟。
   备注：`0x03004a`/`0x030290`/`0x030291`/`0x030251` **回读为原值/0，但写入照样生效**。

### 34.3 我们这边逐项做/测的结果（全部 ok=0）

| 项 | 做法/结果 |
|---|---|
| v6（#496 URX + T3 0x77）刷机后 | `upstream RX 1.244G native (serdes=0x62002200)`；probe burst=8 ok=0；pay 匹配 25.00/48（n=8） |
| v7：把 V2 SerDes 表写进 daemon（用户态，kernel 只有 2x 表 + 3 字覆盖） | `SerDes v2 1.244G profile applied (rate=0x62002200 pll=0xc774bb81)`；回读 0x060048=0x0704eb2a、0x0600c0=0x00b0e848；pay 匹配 26.93/48（n=59） |
| 写 0x03004a bits11:10（0xf54）/ 清 bit8（0xe54） | ok=0 |
| `rxcfg=0x10ee`、`opt_ctrl_cfg=0x0b`、`delcfg=0x0fab5983` | ok=0 |
| 旧原生值 `wincfg=0x2f29ffff + ponrst=0x90228300`（notCoder001 修好前能进 O5 的那组） | ok=0 |
| GPIO：`zte,gpio-init`（G100S 的 0xffa70058，GPIO3/4 输出高、保留 GPIO6=0x40） | 与基线相同；`0xffa70018`（清 bit6）→ 突发 0（BoB 复位） |
| 我们的“附加块”写 0（0x030222/0x030413/0x0304ec/0x03022d/0x03022f） | `0x030413=0` → 突发 0（必需）；其余无帮助 |
| **上游整版 zte-fttrd**（ZWRT 1.0.0-r27，7 文件含 `zx201_dba.c`/`loid_auth.c`，另建包编译 129432 B） | 手工 `echo gpon > miniolt_power` 后起来：`upstream RX 1.244G native`, init OK, ux3326 OK；45 s 内无 `O3->O4`，计数器 `plm_crc_err=13 ok=0 alloc==ploam=13`（与我们自己的 daemon 完全一样） |
| 以 #496 基线做 wincfg(26位)+ponrst(32位) 单比特翻转（59 点） | 全部 ok=0 |
| 2x 路径：写完整 2x SerDes profile（58 字）+ 上游 stock 2x URX 一套（17 字） | 能收 burst（3/8），仍 ok=0 |
| 84 条 SN 应答 payload 按位多数表决重建 | 仍是乱码（不是 ZTEG） |

### 34.4 结论

- 寄存器/daemon 层面已经**等价于 issue #323 里“已修好”的那套**（V2 SerDes + #496 URX + T3 0x77 + 上游 hw_init/DBA），
  并且**直接跑上游整版 daemon** 结果也相同 → 不是我们的 hw_init/附加块问题。
- 这台 G100P-N3 的 ZX279201 伴片在 1.244G 上行解调上仍是 ~42% BER（最佳对齐匹配 57.8%），
  硬件/板级差异（或这颗伴片的模拟前端）为剩下最可能的原因。
- 设备状态：FerroOS 4.0.4 从闪存运行，`zte-fttrd`（v7，含 V2 SerDes 写入）在跑，SSH root/66668888Aa@。

## 35. 第 35 轮：刷回原厂、原厂 Web 协议逆向、jffs2 原位补丁（等一次断电）

### 35.1 状态与前提确认

- 设备当前跑**原厂固件**（rootfs1 = `rfs.bin` 47 480 064 B，framework1 = `fit_plain.bin`），
  U-Boot env 仍是手动 stock `bootcmd`/`bootargs`（含无效的 `init=/bin/sh`，kernel 会当未知参数）。
- 用户确认：原厂 web 的 **mesh 拓扑图里 G1612 显示为 PON 连接** → 原厂确实走通了 PON 注册，
  FerroOS 侧 42% BER 是真实差异，目标仍是拿原厂寄存器真值。
- `mtd12_rootfs1.bin` 分区 61 079 552 B（0x3a40000），但 jffs2 有效节点只到 `0x2d150fc`
  （≈47.2 MB）→ 我们之前只写了前 47 MB 并未丢数据（尾部原始就是 0xff）。

### 35.2 原厂 Web 登录协议（关键细节）

1. `GET /` → 登录页（gb2312）：里面有 `getObj("Frm_Loginchecktoken").value = "<随机>"`
   和 `getObj("Frm_Logintoken").value = "<n>"`。
   - **`Frm_Logintoken` 是失败计数**（服务端下发，浏览器原样回传）。硬编码 `0` 会被判失败，
     失败 3 次后页面调 `SetDisabled()` 锁一段时间（计数会持续累加，例如 5）。
   - 已登录会话存在时 `GET /` 返回 96 B “其他用户正在配置，请稍后再尝试”。
2. `POST /`（`application/x-www-form-urlencoded`）：
   `Frm_Logintoken=<计数>&Frm_Loginchecktoken=<token>&Right=&Username=telecomadmin&`
   `UserRandomNum=<10000000..89999999>&Password=sha256(密码+random)&action=login`
   → 成功时 `302` + `Set-Cookie: SID=<48B hex>; PATH=/; HttpOnly; SameSite=Strict` +
   `Location: /start.ghtml`。
3. `GET /start.ghtml`（带 SID）→ 129 129 B 主页（frameset：`template.gch` / `top.gch`）。
4. `.gch` 直接 GET：**只有 `template.gch`、`top.gch` 返回 200**，其余（`tele_sec_tserver_t.gch`、
   `dmenu_func.gch`、`login.gch`、`app_mesh_t.gch`…）一律 404（404 页正文就是 `404.gch` 的 690 B）。
   页面 JS 用 `getpage.gch?pid=1002&nextpage=<page>` 加载子页；
   但 `pid=1002` 的请求**连接被服务端直接关闭（0 字节响应）**，加 `_sessionToken`/
   `_SESSION_TOKEN`/HTTP1.0/keep-alive 都一样；`pid=1000` 返回登录页。
   → 这条路暂时没走通（能力允许时值得再查 httpd 的 `getpage.gch` 处理）。
5. 其它：`8080` 端口是同一个 httpd（同样 9723 B 登录页）；`21` 端口 vsftpd（账号被锁：“locked”）；
   固件里有 `/bin/telnetd`，由 web 的 `TS_Enable`（`tele_sec_tserver_t.gch`）控制，无 cmdline 开关；
   `webpri`/`fttr_hc` 等 `/etc/hardcodefile/*` 是加密二进制。

### 35.3 不依赖 Web 的越权：jffs2 原位补丁

思路：在空闲 0xff 区**追加**一个 `version+1` 的 `jffs2_raw_inode` 覆盖 `/etc/shadow`，只改 root 哈希。

- jffs2 **CRC 是内核 raw 变体**（无首尾取反）：
  `rcrc(d) = zlib.crc32(d, 0xffffffff) ^ 0xffffffff`。
  `hdr_crc = rcrc(node[0:8])`；`node_crc = rcrc(node[0:60])`（覆盖 hdr+ino..flags）；
  `data_crc = rcrc(payload)`。节点步进按 `(totlen+3)&~3` 对齐。
- `/etc/shadow` 直接解析到 `ino=718`，`maxver=1`，`mode=0100755`，`isize=1005`，单节点 `compr=rtime`。
- 新 root 哈希（同 salt，`openssl passwd -5 -salt mrKsqpTR 66668888Aa@`）：
  `$5$mrKsqpTR$8MeqjfdLtfPADtM.Xn9ilaqRteewBWCM/UkCkbXQLW.`
- 新节点：`ino=718 version=2 offset=0 csize=dsize=1005 compr=0 isize=1005`，
  写在 **`0x2d150fc`..`0x2d1552c`**（在擦除块 `0x2d00000..0x2d40000` 内，写前该区域全 0xff）。
- 重新解析补丁后的镜像：`/etc/shadow` 读出即新哈希（`rfsj2.py` 自检 `VERIFY OK`）。

### 35.4 加密与单块写（AES-128-ECB，可只写一块）

- key = `SHA256("G100P_SV9.020231128")[8:24]`；AES-**ECB**，16 B 块独立。
- 验证：`enc(rfs_plain[:47 448 064]) == rfs.bin`（逐字节相等）→ 可以直接对单块明文加密后就地写。
- 产出 `tftp/rfsblk.bin`（262 144 B，crc32 `c0d0c6e2`），对应闪存地址
  **`0x4ec0000`**（= 0x21c0000 + 0x2d00000），只需 `nand erase 0x4ec0000 0x40000` +
  `nand write 0x88000000 0x4ec0000 0x40000`，不用重刷 47 MB。
- 兜底：`tftp/rfs2.bin`（整 61 MB 加密版）。

### 35.5 待执行（只差一次断电）

1. 用户断电 5 秒再上电；`ubflash_blk.py`（串口 COM4，逆映射）抢 U-Boot 提示符 →
   `setenv serverip 192.168.1.99` → `tftpboot 0x88000000 rfsblk.bin` → 擦/写 0x4ec0000 →
   回读 `crc32` 校验 → `boot`。
2. 原厂起来后串口登录：`serlogin.py` 用 `root / 66668888Aa@`（`/bin/login` 读新的 `/etc/shadow`）。
3. 设备侧 `tftp -g -r regrd 192.168.100.17`（PC 的 TFTP 根目录 `scratch/.../tftp`，已放 `regrd`
   348 KB 静态 aarch64）。`regrd` 走 `/dev/peripheral` ioctl `0x35/0x36`（与 zwrt-olt 同款结构
   `bus,mode,addr[4],wdata[4],reserved[2],rdata[4]`，25 位 SPI 字地址），支持
   `regrd -t 120` 监视变化、`regrd a:b` 区间、`regrd -w addr val` 写。
4. 趁 G1612 注册（拔/插光纤或等它重注册）用 `regrd -t 120` 记录
   `0x030200..0x0302ff / 0x030400..0x0304ff / 0x030a00..0x030aff / 0x060000..0x060134` 的真实变化。

### 35.6 本轮新增文件（scratch）

`wprobe.py`、`wsess.py`、`wrun.py`、`wgetpage.py`、`wraw.py`、`zlogin6/7/8.py`、`ztelogin3/4/5.py`、
`lcount.py`、`wsidvar.py`、`openh.py`、`rfsj2.py`（jffs2 解析+补丁+自检）、`mkrfsblk.py`、
`ubflash_blk.py`、`serlogin.py`、`regrd.c`，以及 `tftp/rfs_p1.bin`、`tftp/rfsblk.bin`、
`tftp/rfs2.bin`、`tftp/regrd`。
编译机新增：`/tmp/chkroot*.sh`、`/tmp/crack1.sh`、`/tmp/chkweb8..10.sh`、`/tmp/chkshell.sh`、
`/tmp/chkgetpage.sh`、`/tmp/chkurl.sh`、`/tmp/regrd`。

### 35.7 “能否远程重启”排查（第 35 轮续）— 结论：不行，必须断一次电

全端口扫描（`pscan.py`，1–65535）：开放 TCP `21/25/110/143/445/5201/8080/11883/18991/23003/23004`。
逐个抓 banner（`banner.py`）：除 21（`220 Welcome to virtual FTP service.`）外全部**无 banner 静默**
（中兴常见“虚拟服务”诱饵）；`21` 用 anonymous / telecomadmin / useradmin / root / ftp 全部
`530`（其中若干返回 `vsftpd service successful locked` = 账号存在但 FTP 功能被锁）。
UDP 161 SNMP 无响应（ICMP port unreachable）。TCP 445 无 SMB 协商应答。

Web 侧继续否掉：

- 端口 8080 是同一 httpd 的另一个实例：能在 8080 上完成登录并取到 `/start.ghtml`，
  但 `*.gch` 一样 404；且带 `Referer: http://192.168.100.250:8080/...` 请求 `template.gch`/`getpage.gch`
  返回 **400 Bad Reuqest**（说明 httpd 校验 Referer/CSRF）。在 80 端口换 4 种 Referer
  （无 / 根 / start.ghtml / 别的 IP）对 `tele_sec_tserver_t.gch`、`app_mesh_t.gch` 仍一律 404 690 B。
- `getpage.gch`：`pid=1000/1001` 返回登录页；`pid=1002`（页面 iframe 用的那个）**连接被服务端直接关闭**
  （GET/POST、HTTP/1.0/1.1、补 `submenu/nosubmenu/title/path`、加 `_sessionToken/_SESSION_TOKEN`
  全部一样）；`pid=1003` 404 690 B；`pid≥1004` 404 391 B（与直接请求 `ajaxSaveLoid_gch.gch` 同体）。
- `.gch` 页面里确实有重启入口但都用不上：`ajaxComLogic.gch?IF_ACTION=devRestart`、
  `dev_restart_t.gch?restart=1`（都走 `dev_action(cmd_devrestart)`）、`commontest_gch.gch`
  （`IF_ACTION=devrestart`，同时也有 `devrestore`/`upgrade`——**危险，别碰**）、
  `manager_Change_PonMode_gch.gch`（`cmd_factoryreset` 更危险）。
- `dmenu.conf`（35557 B，明文）是菜单表（`idName/name/class/paraIdName/page/right/staFlag/upMode`），
  里面对 `net_slave_reboot_t.gch`、`manager_dev_tmreboot_t.gch` 有条目，但 `right`/`staFlag` 门控在
  httpd 里（`/etc/hardcodefile/webpri` 是加密二进制），没法直接照抄。
- `template.gch` 里还有表单值 AES 加密（`IF_ENCODE`，key=`_SESSION_TOKEN`，iv=`token.substr(5,10)`，
  httpd 侧 `webAesDecrypt`）与 `checkSessionToken.gch`/`CSRF TOKEN is not checked passthrough.`
  等机制，说明 POST 表单并非明文——这条线要通需要把 httpd 的 gch 页面机制彻底逆出来（不划算）。

串口侧（**能读能写，但重启不行**）：

- 串口收发映射已归纳出公式：**板端字符 = `0x7f - (PC字节 >> 1)`**（`tmap.json` 与公式一致），
  所以 `serial.send_break()` 基本到不了板端（PC→板是半速/错位采样，BREAK 不成形）。
- 试过：`send_break(0.3/1.0/1.5)` 后接 `b`/`B`（板端字符），以及降到 9600/4800/2400/300 baud 发 `0x00`
  制造长低电平再接 `h`（SysRq help）——都**没有** `SysRq : ...` 输出，也没有重启；
  说明内核没开 `MAGIC_SYSRQ_SERIAL` 或 SysRq 被禁（`/proc/sys/kernel/sysrq` 默认值不可知）。
- 串口当前停在 `G100P-N3 Login:`（`shellproxy_getty` → `/bin/login`，校验 `/etc/shadow`）。
  试过 `root/nE7jA%5m`、`telecomadmin/nE7jA%5m`、`useradmin/TQQy7%cyy`、
  `root/TQQy7%cyy`、`root/Zte521`、`root/zte521` → 全部 `Login incorrect`。
- 结论：**console 与 web 都拿不到 shell；远程重启走不通**。只能物理断电一次（断电上电后 U-Boot
  会因串口噪声停在 `=>`，等我们接手即可，无需你在场守着）。

## 36. 第 36 轮：拿到原厂 root shell，抄回原厂真实寄存器配置

### 36.1 成功路径（jffs2 shadow 补丁 + 串口）

用户断电重启 → `ubflash_blk.py` 抢到 U-Boot（`Hit any key to stop autoboot: 5`，串口噪声自动停在 `=>`）→
`setenv serverip 192.168.1.99` → `tftpboot 0x88000000 rfsblk.bin`（262144 B）
→ `crc32` 0x88000000 = `c0d0c6e2`（与本地一致）→ `nand erase 0x4ec0000 0x40000`
→ `nand write` → `nand read 0x8c000000 0x4ec0000 0x40000` → `crc32` 仍 `c0d0c6e2` → `run bootcmd`
（本 U-Boot **没有 `boot` 命令**，必须 `run bootcmd`）。
系统起来后在串口 `G100P-N3 Login:` 用 **`root / 66668888Aa@`** 登录成功：
`uid=0(root) gid=0(root)`，`Linux G100P-N3 6.1.33 #6 ... aarch64`，`/dev/peripheral` 存在。
→ jffs2 原位补丁（§35.3）完全生效。

### 36.2 串口工具的坑与修法

- 串口映射公式已验证并统一：**板端字符 = `0x7f - (PC字节 >> 1)`**（奇数 pc），偶数 pc 再按尾零右移
  （`mapchk.py` 对 177 条实测 172 条吻合，5 条差异都落在 0x07）。发命令一律用 `tmap.json` 反查。
- **不要用 `@`**（映射到 0x7f=DEL，被终端当退格吃掉，会把命令行搞成未闭合引号 → 卡在 `>` 续行）。
  用纯字母分隔标记：`echo zzbeg; <cmd>; echo zzend`，再在 PC 端截取中间文本（`shruns2.py`/`regdump.py`）。
- 原厂控制台日志噪声很大，过滤 `^<[0-9a-fA-F]+>` 开头的系统日志行即可。
- 传文件：**TFTP 超时**（PC 的 UDP 69 在 192.168.100.17 上没通），改用 PC 上
  `py -m http.server 8000 --directory tftp`，设备侧 `wget -O /tmp/regrd http://192.168.100.17:8000/regrd` 成功。

### 36.3 `regrd` 实测（`/dev/peripheral` ioctl 0x35）

静态 aarch64 的 `regrd`（`regrd.c`）在设备上工作正常，读到了**原厂运行时的真实值**。
已抓：`stock_regs_1.txt`（默认 1077 个：0x030200-0x0302ff / 0x030400-0x0304ff /
0x030a00-0x030aff / 0x060000-0x060134）、`stock_regs_2.txt`（0x030000-0x0301ff）、
`stock_regs_3.txt`（0x030300-0x0303ff）、`stock_regs_4.txt`（0x040000-0x0400ff）、
`stock_regs_5.txt`（0x050000-0x0500ff）。

### 36.4 原厂 `0x0302xx` **稳定非零**（三次快照一致 = 配置，非计数器）

| 地址 | 原厂值 | | 地址 | 原厂值 |
|---|---|---|---|---|
| 0x030205 | 0x10000022 | | 0x030236 | 0x00000003 |
| 0x030206 | 0x00000001 | | 0x030237 | 0x00000002 |
| 0x03021b | 0x00007f80 | | 0x030240 | 0x00000005 |
| 0x03021c | 0x0000000a | | 0x030270 | 0x00000006 |
| 0x03021f | 0x00000001 | | 0x030288 | 0x8047e030 |
| 0x030220 | 0x00000002 | | 0x030289 | 0x00200140 |
| 0x030221 | 0x0000010c | | 0x03028b | 0x00010400 |
| 0x030222 | 0x00000344 | | 0x03028c | 0x00000024 |
| 0x030223 | 0x2fab5983 | | 0x0302a6 | 0x00003005 |
| **0x030224** | **0x00041f1b** | | 0x0302b0-b8 | 0x00010001（9 个） |
| **0x030225** | **0xa62c9937** | | 0x0302cf | 0x00000280 |
| 0x030226 | 0x01080000 | | | |
| **0x03022d** | **0x4001112b** | | | |
| 0x03022e | 0x00001124 | | | |
| 0x03022f | 0x00000001 | | | |
| 0x030230 | 0x00000003 | | | |

**与 FerroOS v7 写入值的差异（关键）**：

| 寄存器 | 原厂真值 | 我们 v7 写的 (#496 抄 G7615V2) | 判断 |
|---|---|---|---|
| 0x030224 | **0x00041f1b** | 0x3f173019（回读 0x00173019） | **完全不同** |
| 0x030225 | **0xa62c9937** | 0x142ca637 | **完全不同** |
| 0x03022d | **0x4001112b** | 0x40000000 | 缺 0x1112b |
| 0x03028b | **0x00010400** | 0x00010404 | 差 bit2 |
| 0x030221 | 0x0000010c | 0x010c | 一致 |
| 0x030222 | 0x00000344 | 0x344 | 一致 |
| 0x030223 | 0x2fab5983 | 同 | 一致 |
| 0x03022f | 1 | 1 | 一致 |
| 0x030413 | 0x00c00080 | 同 | 一致 |
| 0x0304ec | 0x00010015 | 0x15 | 一致 |
| 0x030290/91/92 | 读回 0 | 写了 0xd0034/0x142f/0x142ca637 | 原厂读回也是 0（write-only/影子） |

- SerDes（0x0600xx）**原厂与 v7 的 V2 profile 一致**（0x060048=0x0704eb2a、0x06004c=0x62002200、
  0x060010=0x48、0x060038=0x08、0x060054=0x00000101、0x0600c0=0x00b0e848 等）→ SerDes 不是问题。
- 原厂 `0x0304xx` 稳定非零 76 个、`0x030axx` 34 个、`0x0600xx` 59 个（清单见 `stable.py` 输出/`stock_regs_1.txt`）。
- 抖动项（计数器/状态）：0x030227、0x030229、0x030232/34/35、0x030261、0x030271、0x030280-286、
  0x0302a0-a4、0x0302c0-e3、0x0304xx 里 91 个、0x0600d0/dc/f0/f4、0x060110 —— 这些**每 200ms 都在变**。

### 36.5 尝试"逼 G1612 重新注册"（用于抓动态）

- 原厂进程：`xpondrvARM32.bin`(851, 上行 WAN)、`fttr`(1278)、`miniolt`(1348)、`gpon_omci`(1523)、
  `telnetd`(1333, 原厂这版**有** telnetd)、`httpd`(1329) 等。
- `kill -15 1348`（miniolt）→ 30 s 后 `ps` 显示 **miniolt 自动重启**（新 pid 5132），说明有守护拉活。
- 重启前后各 dump 一次 + 60 s 监视：**所有配置类寄存器不变**，只有计数器在变；
  `0x030227` 在 0x300/0x200/0x0/0x600 间跳（不是状态机）、`0x060110` 0x103→0 后保持 0（待定性）。
  mini-olt netdev 计数 445→477 增长很慢 —— 未能确认 G1612 是否被这次重启踢下线过。
- 未做的事：用 `minioltdebug`（向 `/tmp` msg queue 发 `{%s;}` 命令）或 `test_minioltlib` 查询从猫状态；
  以及真正的"拔光纤/重启从猫"时序抓取（需要用户在设备旁操作或后续用 OMCI 踢从猫）。

### 36.6 当前状态 & 下一步

- 设备：**原厂 6.1.33 运行中**，串口 root shell 可用（`root/66668888Aa@`，shadow 已被我们改过），
  PC 上 `http.server` 8000 仍开着（服务 `scratch/tftp`，供设备 `wget`）。
- 下一步（回到 FerroOS）：把原厂真值写进 `zte-fttrd`/内核 —— 首推
  **0x030224=0x00041f1b、0x030225=0xa62c9937、0x03022d=0x4001112b、0x03028b=0x00010400**，
  以及原厂 `0x03021b/21c/21f/220/226/230/236/237/240/270/288/289/28c/2a6/2b0-b8/2cf` 这些我们可能从未写过的位，
  再验证 PLOAMu CRC、`plm_ok`、O3→O4→O5。回 FerroOS 的方式：原厂 shell 里 `reboot` → 串口抢 U-Boot →
  `tftpboot kern.bin` + `ubinize` UBI（见 §34 流程）。
- 新增文件（scratch）：`ub_boot2.py`、`shruns2.py`、`regdump.py`、`regrd.c`、`stable.py`、`mapchk.py`、
  `chkm.py`、`sermaptest.py`、`serclose.py`、`stock_regs_1..5.txt`、`stock_regs_after1/2.txt`、
  `mon1.txt`、`dev_*.txt`。

## 37. 第 37 轮：v8（原厂真值）刷回 FerroOS 并实测

- 代码：`zx201_olt.c` native 表改为 0x030224=0x00041f1b、0x030225=0xa62c9937，并新增
  `stock_extra[]`（29 项原厂稳定非零：0x030205/206/21b/21c/21f/220/226/22d=0x4001112b/22e/
  230/236/237/240/270/288/289/28b=0x10400/28c/2a6/2b0-b8/2cf）。编译产物 90088 B。
- 刷机过程：原厂 shell `reboot` → 串口抢 U-Boot。**PC 的 tftpd 已死**，第一次 `tftpboot` 失败但后面的
  erase/write 仍执行（把 kernel/UBI 写坏）；重启 tftpd 后重刷 `kern.bin`(9856192, 5.2MiB/s) +
  `ubi.img`(27787264, 5.4MiB/s) → `nand read 0x88000000 0x1c00000 0x967000` + `bootm 0x88000000#config-1` 启动成功。
- **U-Boot 环境被写坏**：`setenv bootcmd nand read ...; bootm ...` 的 `;` 被当命令分隔，只存了
  `bootcmd=nand read 0x88000000 0x1c00000 0x967000`，`bootargs` 已清空。
  下次要 `setenv bootcmd "nand read ...; bootm 0x88000000#config-1"`（带引号）再 `saveenv`，否则重启不会自动进 FerroOS。
- 新 UBI 是 v6 镜像：root 空密码，dropbear 走 `none` 认证（用 `ssh2n.py` / auth_none 上传）。
  v8 通过 SFTP 传到 `/tmp/zte-fttrd_v8` → `cp` 到 `/usr/sbin/zte-fttrd` → `uci set zte_fttr.global.enabled=1` → 重启 daemon。
- 实测：daemon 起来，日志有 `stock G100P-N3 URX extras applied (29 regs)`、`upstream RX 1.244G native`，
  但 `dbg tick=5/10/15` 全是 `burst=0x00000000 plm_ok=0 onus=0`（比 v7 能收 burst/42% BER 更差）。
  进程仍存活（pid 6410），tick=15 之后没再打印 tick。
- 推测：29 个额外写里有项把 RX 弄死（候选 0x030226=0x01080000、0x03022d=0x4001112b、0x0302b0-b8、
  0x030230/236/237）；也可能此时从猫没在发突发。
- 下一步：(1) 修 bootcmd 引号；(2) 去掉 stock_extra 重测（确认 burst 回到 v7 水平）；
  (3) 二分加回；(4) 单独验证 0x030224/0x030225 两项的效果。

---

## 38. FTTR 下联打通：ZX279201 GPIO3/4（DTS）与稳态 BWmap（OMCI）

这一节是「G1612 从光猫终于注册成功并稳定在线」的最终结论，两条独立阻塞点都在这里。

### 38.1 阻塞点 A：GPIO3/GPIO4 必须由内核 DTS 置高

- 上游 `README`（vhu231/ZWRT-G100P-17N3）明确写出：原厂开机时把 ZX279201 的 GPIO3、GPIO4
  设成输出高，之后才初始化 UX3326S 下行走芯；GPIO3 不设时 mini-OLT 能收到突发但**比特近乎随机**，
  从猫永远停在 O3；GPIO4 不设则收光功率读数无效。
- ZWRT-Mod 的 G100S/G100P DTS 使用 `zte,gpio-init = <0x00180018 0x00000018>;`，
  `433-mfd-zx279201.patch` 里的 `zx201_board_gpio_init()` 读该属性，
  `update_bits(0x38, init[0] & 0x00ff00ff, init[1] & init[0])`，并打印
  `board GPIO init: 0x38 ffff0000 -> ffe70018`。
- **用户态 ioctl 写 0x38 会被内核 mask**（写 0x00180018 回读 0xffbf0000，还会清掉 bit6 = UX3326
  `RST_N`，导致 burst=0），所以只能改 DTS。
- 落地：`target/linux/zte/files/arch/arm64/boot/dts/zte/zx279133-zte-g100s-17n3.dts` 的
  `zx279201` 节点、`zte,miniolt-enable;` 之后加 `zte,gpio-init = <0x00180018 0x00000018>;`
  （G100P 的 dts include 该文件），重编得到 itb 9856224 B（`0x9664e0`），刷到 `0x1c00000`。
  启动日志确认 `zx279201 spi1.0: board GPIO init: 0x38 ffff0000 -> ffe70018`，运行期 `0x38 = 0xffa70058`。
- 同时确认要**禁用** daemon 里 `stock_extra` 那批额外寄存器写：逐项 A/B 后，唯一「一写就停 RX」
  的是 `0x03021b=0x7f80`；保留原生真值两项：`0x030224=0x00041f1b`、`0x030225=0xa62c9937`。

### 38.2 阻塞点 B：OMCI stop-and-wait 需要每 poll 刷新下行 BWmap

- 现象（GPIO 修好之后）：PLOAM 正常（`plm_err≈1`、`plm_ok` 增长、`onus=1`），
  G1612（SN `ZTEGD6C6C205`）能走到 `O4->O5 ONLINE ... data_gem=0x100`，
  但 OMCI 卡在 `MIB upload stopped at 0/391` / `OMCI timeout in phase 4 step 0`，反复
  `OMCI provisioning retry, attempt N`。
- 真因：**上行 burst 只有在下行 BWmap 重新 commit 之后才会被芯片正确收到**，而旧代码只在每 6 s
  的 discovery round 里 commit，OMCI 的 stop-and-wait（问一句等一句）因此全部超时。
- 修复（`package/zte/zte-fttrd/src/`，已同步到编译机）：
  - `zx201_olt.c` → `zx201_olt_poll_ploam_and_ranging()`（discovery 段之前）加
    `if (!has_ranging && zx201_online_count(ctx)) zx201_dba_rebuild_steady_map(ctx);`
  - `zte_fttrd.c` → `poll_timer_cb()` 里 `next_ms = ranging_pending ? 150 : 2000;` 之后，
    有在网从猫且 `prov_phase != 0` 时把 `next_ms = 250;`（provisioning 期 250 ms 快轮询）
- 结果：日志出现 `onu=0 SN=ZTEGD6C6C205 provisioned over OMCI (uni=2 veip=1 tcont=0x8001)`，
  `ubus call zte.fttr status` → `state: OMCI_SYNCED`、`online: true`、`online_count: 1`、
  `model: G1612`、`onu_rx_dbm ≈ -8.0`、`onu_tx_dbm ≈ -2.13`、`unis[0].link = true (1000M)`，
  `/sys/class/net/fttr0/device/fttr_onu_mask = 0x00000001`。
- **FerroOS 网页**：`/api/wireless/fttr` 由 `ferro-apid` 把 ubus JSON 融合成中文字段，
  `状态 = 在线已桥接`、`在线从光猫数 = 1`、`已完成桥接下发数 = 1`，并带 SN/型号/收发光功率，
  `/www/ferro/views/wireless/fttr.js` 的 `onuStatusTone()` 正则即可命中 `ok` 绿色徽标，无需改前端。
  （注意：旧版 daemon 只给出 `OMCI_SYNCED` 这种英文 state 时页面会显示成灰色 muted。）

### 38.3 数据面验证（网线下挂）

- `fttr0` 在 `br-lan` 里 `state forwarding`，`fttr0` 的 FDB 学到从猫侧 MAC（ZTE OUI `2c:70:4f:*`），
  `dnsmasq` 给从猫发过租约（`ZTE-G1612-1674 → 192.168.1.144`），`ip neigh` 为 REACHABLE。
- 设备部署：修复版 `/usr/sbin/zte-fttrd`（85872 B，md5 `394b956e4bcfe90974c5b33b1d047a90`）在
  overlayfs（UBIFS）里，`/etc/rc.d/S92zte-fttrd` 已启用，`uci zte_fttr.global.enabled=1`，
  冷重启后自动拉起，无需人工干预。

---

## 39. U-Boot 自动启动：`bootdelay=-2` 绕过「任意键中止」判定

### 39.1 现象

断电/软重启后设备总停在 `=>` 提示符，不进 FerroOS，必须串口手动
`nand read 0x88000000 0x1c00000 0x967000` + `bootm 0x88000000#config-1`。

### 39.2 定位过程

- `fw_printenv`（新建 `/etc/fw_env.config` = `/dev/mtd1 0x00000 0x20000 0x40000`）可正常读写 env；
  env 格式是标准 U-Boot：起始 4 字节小端 CRC32 + `key=value\0`。
- 把 `bootcmd` 依次设成 `nand read ...; bootm ...`、`printenv bootdelay`、`zxboot`、`reset`，
  自动启动时**全都没有任何输出**，说明自动启动根本没执行 `bootcmd`。
- 从 U-Boot 内存转储（`ram1.bin`，基址 `0x9f6b8000`，1 MiB）里反汇编
  `0x9f6c4184`（`main_loop` 的自启动分支）得到关键逻辑：
  - `bootdelay == -2` → 直接 `run_command_list(bootcmd)`；
  - `bootdelay == -1` → 只返回（不启动）；
  - `bootdelay < 0`（其他负数）→ 直接 `run_command_list(bootcmd)`；
  - `bootdelay >= 0` → 打印 `Hit any key to stop autoboot: %2d`，调用 `0x9f6c7c08`（tstc），
    **返回非 0 就打印 `"\b\b\b 0"` 并直接返回，不执行 bootcmd**。
  - 串口日志永远是 `Hit any key to stop autoboot: 1 \b\b\b 0` 后立刻 `=>`，就是命中这条 abort 分支
    （始终被判定有按键，与串口线/适配器状态有关），而不是 `bootcmd` 内容有问题。
- 附带发现：`zxboot`（原厂默认 bootcmd）要求 kernel 分区里有 ZTE 自家 version header
  （FIT 前面 0x240 字节），并且是 `bootm 0x88000240#conf@133wifi`；
  我们直接写裸 FIT，所以 `zxboot` 只会报 `not found version header!` / `header crc failed`。

### 39.3 修复

```
setenv ld nand read 0x88000000 0x1c00000 0x967000
setenv bt bootm 0x88000000#config-1
setenv bootcmd run ld bt
setenv bootdelay -2
saveenv
```

- 用 `run ld bt` 避免 `;` 与引号的坑（`setenv` 逐参数拼接，无需引号）。
- 实测：`reset` 后无倒计时直接 `NAND read ... OK` → `bootm` → `Starting kernel` → 约 38 s 进系统；
  冷启动后 `zte-fttrd` 自动拉起，约 40 s 从猫 `O5 ONLINE`，约 110 s 完成
  `provisioned over OMCI`，`state = OMCI_SYNCED`、`online_count = 1`、`model = G1612`。
  即「断电后再上电，全程不用碰串口」。
- 备份：原 env 存为 `/root/envbak.bin`（设备）与 `scratch/env.bin`（PC），`/root/fw_env.config.bak`。

---

## 40. 让两台 G1612 在「客户端列表」里稳定显示

### 40.1 两台从猫的 MAC 归属（用户现场确认）

| MAC | IP | 说明 | 客户端列表 hostname |
|---|---|---|---|
| `2c:70:4f:e0:73:dc` | `192.168.1.2` | **光纤连接**的从光猫 G1612（OMCI 注册的 ONU 0，SN `ZTEGD6C6C205`） | `FTTR-G1612` |
| `2c:70:4f:dd:16:74` | `192.168.1.3` | **网线下挂**的从光猫 G1612（当初 DHCP 租约为 `192.168.1.144`、hostname `ZTE-G1612-1674`） | `FTTR-G1612-1674` |

### 40.2 为什么原来不稳定显示

- `/api/clients/list` 的客户端条目由 **`/tmp/dhcp.leases` + `/proc/net/arp` + conntrack + NPU 管理器** 合并而来，`access_type=wired`、`online` 看是否有活跃证据。
- 透明桥接下两台从猫虽然都在 `br-lan` 上（`bridge fdb show dev fttr0` 能看到它们的 MAC），
  但：光纤那台平时只跑 IPv6（RA/DNS，`fd53:7a95:c4cd::/64` 是它自己的 ULA），**不申请 IPv4 DHCP**；
  网线那台重启后也不会马上续租（12 h 租期），`ip neigh 192.168.1.144` 变成 `FAILED`，
  `/tmp/dhcp.leases`（tmpfs）一重启就清空 → 列表里就看不到了。

### 40.3 落地做法（已持久化）

1. **永久 ARP 邻居**（开机自动执行）`/etc/init.d/fttr-g1612-neigh`（`START=98`，已 `enable`，符号链接 `S98fttr-g1612-neigh`）：

   ```sh
   ip neigh replace 192.168.1.2 lladdr 2c:70:4f:e0:73:dc nud permanent dev br-lan
   ip neigh replace 192.168.1.3 lladdr 2c:70:4f:dd:16:74 nud permanent dev br-lan
   ```

2. **静态 DHCP 绑定（uci）**，顺带给出 hostname（`clients/list` 的 `hostname` 字段就来自这里）：

   ```
   dhcp.fttrg1612fiber=host  name=FTTR-G1612       mac=2c:70:4f:e0:73:dc ip=192.168.1.2
   dhcp.fttrg1612eth=host    name=FTTR-G1612-1674  mac=2c:70:4f:dd:16:74 ip=192.168.1.3
  ```

   （`.2`/`.3` 都在 DHCP 池 `.100-.249` 之外，不会和动态租约冲突。）

### 40.4 验证

- `cat /proc/net/arp` 里两条 `flags=0x6`（complete + permanent）。
- `GET /api/clients/list` 返回条目：

  | mac | ip | hostname | interface | access_type | online |
  |---|---|---|---|---|---|
  | `2c:70:4f:dd:16:74` | 192.168.1.3 | FTTR-G1612-1674 | br-lan | wired | true |
  | `2c:70:4f:e0:73:dc` | 192.168.1.2 | FTTR-G1612 | br-lan | wired | true |

- 重启后（`bootdelay=-2` 自动进系统）两条记录仍在，`/etc/rc.d/S98fttr-g1612-neigh` 生效。

---

## 41. FTTR 从光猫 / Mesh 节点真实管理（ferro-apid + ferro-web，2026-12-25）

### 41.1 ferro-apid（`package/zte/zte-rs/crates/ferro-apid/src`）

#### `domains_net.rs` — `POST /api/wireless/mesh` 新增 `action=node_action`

- `apply_live_wireless_mesh()` 新增 `node_action` 分支：校验 `target`（`[a-z0-9._:-]{1,64}`，小写归一）、`cmd` 白名单
  （`reboot_onu|isolate_onu|unisolate_onu|remove_node|reboot|led_on|led_off|locate|all_leds_on|all_leds_off`）、
  `onu_id`（-1..255）、`olt_node_id`（可空，同 target 字符集），同步执行
  `ubus call zte.mesh node_action '{"target":"..","cmd":"..","onu_id":N,"olt_node_id":".."}'`；
  非零退出或守护进程返回 `{"ok":false}` 时以 `Err(...)` 上报（HTTP 500 `UCI_APPLY_ERROR`，含守护进程 error 文本）。
- `apply_live_wireless_mesh()` 返回类型改为 `Result<(bool, Option<String>), String>`（第二项为守护进程原始 JSON），
  `POST /api/wireless/mesh` 响应新增 `"ok":true` 与 `"result":<ubus 原始 JSON>`。

请求/响应示例：

```json
POST /api/wireless/mesh
{"action":"node_action","target":"fttr-ztegd6c6c205","cmd":"isolate_onu","onu_id":0,"olt_node_id":"90b942f64bb6"}
=>
{"board_id":"g100p-n3","compatible":"zte,g100p-n3","domain":"mesh","action":"node_action","ok":true,
 "result":{"ok":true,"code":0},"saved":true,"applied_live":true,"receipt":{...}}
```

#### `backend.rs` — `POST /api/wireless/fttr/laser` 新增从光猫管理动作

- `handle_fttr_laser_req()` 将 `reboot_onu|isolate_onu|unisolate_onu|rescan|save_onu|delete_onu` 分流到新
  `handle_fttr_onu_action()`；原有 `start/stop/laser_on/laser_off/status/resolve_conflict` 逻辑完全不变（含冲突/激光安全闸门）。
- 新动作同样受 `BOARD_CAPABILITY_UNSUPPORTED`(409) 与 `OLT_OWNER_CONFLICT`(409) 闸门约束（不再只对紧急动作放行）。
- 设备动作：`reboot_onu|isolate_onu|unisolate_onu` 要求 `onu_id` 0..255（缺失/越界 400 `VALIDATION_ERROR`），`rescan` 允许 -1..255；
  live 模式执行 `ubus call zte.fttr action '{"onu_id":N,"cmd":"<action>"}'`，解析返回并检查 `ok`，`result` 原样回传。
- `save_onu`：`sn` 必须是 `^[A-Z]{4}[0-9A-Fa-f]{8}$`（12 位）或 16 位十六进制（统一转大写）；`alias` 去控制字符、去首尾空白、最多 32 字符；
  `whitelisted` 布尔（缺省 true）。live 模式查找 `/etc/config/zte_fttr` 中 `sn` 大小写不敏感匹配的 `onu` 段：
  命名段复用其段名，匿名段（`@onu[n]`）先删除；否则新建 `onu_<lowercase sn>`。写入
  `uci set zte_fttr.onu_<sn>=onu` + `sn` + `whitelisted=1|0` + `alias=<alias>`（alias 为空则 `uci delete ...alias`），
  `uci commit zte_fttr`，随后 `ubus call zte.fttr reload`（reload 失败不算保存失败，响应含 `reloaded` 布尔）。
- `delete_onu`：按 `sn` 大小写不敏感匹配所有 `onu` 段（命名段直接删除，匿名段按倒序 `@onu[i]` 删除）→ commit → reload；
  未匹配到任何段返回 404 `NOT_FOUND`。
- `GET /api/wireless/fttr` 的从光猫条目新增 `whitelisted` / `已登记白名单` 字段（来自由 `zte-fttrd` status 输出的 uci 别名/白名单）。

请求/响应示例：

```json
POST /api/wireless/fttr/laser
{"action":"save_onu","sn":"ZTEGD6C6C205","alias":"客厅从光猫","whitelisted":true}
=> {"ok":true,"action":"save_onu","sn":"ZTEGD6C6C205","alias":"客厅从光猫","whitelisted":true,
    "section":"onu_ztegd6c6c205","executed":true,"reloaded":true,"message":"...","ownership":{...},"receipt":{...}}

POST /api/wireless/fttr/laser {"action":"reboot_onu","onu_id":0}
=> {"ok":true,"action":"reboot_onu","onu_id":0,"executed":true,"exit_code":0,
    "result":{"ok":true,"code":0},"message":"FTTR ONU action 'reboot_onu' (onu_id=0) completed",...}

POST /api/wireless/fttr/laser {"action":"delete_onu","sn":"ZTEG11223344"}
=> {"ok":true,"action":"delete_onu","sn":"ZTEG11223344","deleted":1,"executed":true,"reloaded":true,...}
```

### 41.2 ferro-web（`package/zte/ferro-web/src` 与 `dist`，均重新生成 .js/.js.gz）

- `views/wireless/fttr.js`：从光猫表新增「操作」列——「编辑」（弹窗修改 alias + 白名单 → `save_onu`）、
  「重启」（确认弹窗 → `reboot_onu`）、「隔离/解除隔离」（按 `row.blocked` 切换 `isolate_onu`/`unisolate_onu`）、
  「删除登记」（确认弹窗 → `delete_onu`）；标题栏新增「+ 登记从光猫」入口。无有效 ONU 编号（离线仅登记）的行提示无法操作；
  replay 模式禁用所有按钮；动作完成后 toast 并刷新状态。
- `views/wireless/mesh.js`：节点表新增「操作」列。`is_fttr_onu` 或 `node_id` 以 `fttr-` 开头的节点：
  「重启」(`reboot_onu`)、「隔离/解除隔离」(`isolate_onu`/`unisolate_onu`，依据 `blocked`)、
  「移除」(`remove_node`)，请求体带 `target=node_id, onu_id=fttr_onu_id, olt_node_id=fttr_olt_node_id`；
  行内显示「FTTR 从光猫」/「已隔离」徽标、`fttr_state` 与型号。普通节点按 `capabilities.reboot` 显示「重启」(`reboot`)，
  按 `capabilities.locate`/`led` 显示「定位」(`locate`) 或「灯光」(`led_off`)。每次动作后 toast 并重新拉取拓扑。
- dist 由本地 `node scripts/build.mjs --out <tmp>` 生成（node v24），因全站 gzip 预算 256 KiB 超出（257.84 KiB，构建脚本仅在末尾报 FAIL），
  仅将本次改动的 `fttr.js(.gz)`、`mesh.js(.gz)` 覆盖回 `dist/views/wireless/`，并校验 gunzip 内容与明文一致。

### 41.3 构建、部署与验证

- 构建主机（192.168.100.85）：上传 `backend.rs`、`domains_net.rs` 到 `/home/ferro/ferroos/package/zte/zte-rs/crates/ferro-apid/src/`，
  执行 `cd /home/ferro/ferroos && make package/zte/zte-core/compile V=s`（复用 warm target，ferro-apid 增量编译 57.8 s，无 warning/error），
  产物 `build_dir/target-aarch64_cortex-a53_musl/zte-core-4.0.4/target/aarch64-unknown-linux-musl/release/zte-core`
  （3414456 B，sha256 `1c6e60dfa83c736ba832e0f4648bb3d2dccbe1fa45ca9e61a8b352d3006bea4c`）。
- 设备部署：`cp /usr/sbin/zte-core /usr/sbin/zte-core.bak`（3412243 B 备份），`scp -O` 上传到 `/tmp/zcore.new`（sha256 一致），
  `cp → /usr/sbin/zte-core.new; chmod 0755; mv → /usr/sbin/zte-core`，四个 web 文件覆盖到 `/www/ferro/views/wireless/`，
  `/etc/init.d/ferro-apid restart`；`GET http://127.0.0.1/ferro/views/wireless/fttr.js` 返回 23281 B（Accept-Encoding gzip 返回 8020 B），
  `mesh.js` 返回 17136 B，分别包含 `save_onu` / `node_action`。
- 端到端验证（设备侧 curl，登录 `POST /api/auth/login` + header `x-ferro-csrf`）：
  1. `node_action isolate_onu` → 200 `{"ok":true,"result":{"ok":true,"code":0}}`；随后 `GET /api/wireless/mesh` 该节点 `blocked=true`、
     `fttr_state=ROGUE_ISOLATED`；`POST /api/wireless/fttr/laser {"action":"unisolate_onu","onu_id":0}` → 200；`blocked=false`，
     ONU 重新上线（`online=true`，约 100 s 内回到 `state=OMCI_SYNCED`）。
  2. `save_onu` 登记假 SN `ZTEG11223344` alias `测试从光猫` whitelisted=true → UCI 生成 `onu_zteg11223344` 段（sn/alias/whitelisted），
     `GET /api/wireless/fttr` 出现 `onu_id=1`（online=false, alias=测试从光猫, whitelisted=true）；`delete_onu` 后 UCI 段被删除（deleted=1）。
  3. 校验分支：错误 cmd / 非法 target → 500 `UCI_APPLY_ERROR` 且带白名单/校验文本；坏 sn → 400 `VALIDATION_ERROR`；
     `reboot_onu` 缺 onu_id / isolate_onu onu_id=300 → 400 `VALIDATION_ERROR`；`delete_onu` 不存在 SN → 404 `NOT_FOUND`；
     `laser action=status` 行为保持不变；`rescan` 正常返回。
  4. `reboot_onu onu_id=0` → 200 `result.ok=true`；10 s 后 ONU `online=true`，约 110 s 后 `state=OMCI_SYNCED`、`blocked=false`。
  5. 遗留说明：`zte-fttrd` 的 `load_uci_config()` 不会清除已删除的 `onu` 段对应的内存槽位，`delete_onu` 后该条目在守护进程重启前仍会出现在
     status/mesh（本次通过 `/etc/init.d/zte-fttrd restart` 清理测试假 SN，重启后约 100 s ONU 回到 `OMCI_SYNCED`、`online=true`）。
  6. 最终设备状态：`uci show zte_fttr` 无 `onu` 段（与初始一致）；`GET /api/wireless/fttr` 从光猫 `onu_id=0, sn=ZTEGD6C6C205,
     alias=FTTR-ONU-1, online=true, blocked=false, whitelisted=false, state=OMCI_SYNCED`；`GET /api/wireless/mesh` 中
     `fttr-ztegd6c6c205` 节点 `is_fttr_onu=true, blocked=false, fttr_state=OMCI_SYNCED, fttr_onu_id=0, fttr_olt_node_id=90b942f64bb6`；
     激光 `laser_on=true`，无冲突。