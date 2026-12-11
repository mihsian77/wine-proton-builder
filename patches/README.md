# patches — 补丁登记与分级

所有进构建的补丁必须先在 `manifest.tsv` 登记（file / tier / since / until / critical），
构建用 `scripts/apply-patches.sh` 按表应用，每件补丁的落账状态见构建产物 `patch-log-<ver>.txt`。
新增、停用、改基线区间都必须同步改 `manifest.tsv` 和本表，一单元一 commit。

## 分级语义

- **core**：任何 profile 都打（路径修正这类底座补丁）。
- **enhanced**：仅 `profile=enhanced` 打（增强补丁集）。
- **critical=yes**：应用失败 = 构建失败。关键补丁跳过=失败，上游上下文变了就去修补丁，不许静默丢。
- **critical=no**：应用失败记 SKIPPED 跳过（留给实验性补丁用）。
- **since/until**：适用 wine 基线区间（含端点，空 until=无上界），不匹配记 `SKIPPED|version_mismatch`。

patch-log 状态：`APPLIED`（本次应用）/ `ALREADY`（已应用过，幂等）/ `SKIPPED`（可选失败或基线不匹配）/ `FAILED`（关键失败）。

## 一、已打入（当前全部登记在 manifest.tsv）

| 补丁 | 档 | 基线 | 关键 | 用途 |
|---|---|---|---|---|
| winlator-glibc-paths.patch | core | ≥11.0 | yes |（10.10 由 bruno/0002 承担，互斥）|  Android/Winlator 容器路径修正（ntdll/unix/server.c、server、unicode 的 com.winlator 路径） |
| dlls_dnsapi_libresolv.c.patch | enhanced | ≥10.10 | yes | dnsapi 走 resolv.conf 解析（容器内 DNS 兼容） |
| dlls_midimap_Makefile.in.patch | enhanced | ≥11.0 | yes | midimap 链接 ws2_32（与下一行同组） |
| dlls_midimap_midimap.c.patch | enhanced | ≥11.0 | yes | MIDI mapper 修正 |
| dlls_user32_Makefile.in.patch | enhanced | ≥10.10 | yes | user32 构建依赖修正 |
| dlls_win32u_clipboard.c.patch | enhanced | ≥10.10 | yes | 剪贴板格式查询修正（NtUserIsClipboardFormatAvailable） |
| dns-timeout-guard.patch | enhanced | ≥10.10 | yes | ntdll loader 初始化 DNS 配置，防解析超时挂死 |
| win32u-font-grayscale.patch | enhanced | ≥11.23 | no | GDI 字模掩码强制灰度（只关 subpixel 策略，hinting 不动）；思路参考 as14725836（其仓无许可证），代码为本仓独立实现 |

## 10.10 上游回移件（aresgod70 来源，2026-12-11 收）

从 `aresgod70/wine-10.10-custom`（LGPL-2.1 系 wine 上游代码回移）挑出的净增件，全部 since=10.10 until=10.10（10.11/10.12 已吸收的上游改动，11.x 线不打）：

| 文件 | 内容 |
|---|---|
| backport-ir50_32-fixes.patch | ir50_32 Indeo5 解码修复九件合集（RGB565/错误码/尺寸校验），老游戏视频 |
| backport-cfgmgr32-mapcr.patch | cfgmgr32 CM_MapCrToWin32Err 实现 |
| backport-10.12-media.patch | winegstreamer/mf/mp3dmod/dsound/winepulse 媒体栈批量回移 |
| mmdevapi-audio-session.patch | mmdevapi AudioSessionNotification 音频会话通知 |
| backport-misc-ole-quartz-esync.patch | olepicture/quartz presenter/esync 小修（须排在 media 件之后） |
| gdiplus-clip.patch | gdiplus 可见区域裁剪修正 |

不收的部分（有据）：ir50 测试件含二进制测试数据移动，GNU patch 管线打不了，跳过；rtworkq/ntdll 线程池测试件无配对修复，跳过；gamepad 件与 Bruno 手柄栈重复；configure.lineno 生成物、.vscode 杂项剔除。

## 10.10 基线说明

wine-10.10 构建**不走 wine-mirror 官方 tag**，直接以 `brunodev85/wine-10.10-custom`（官方 winlator 定制树，48 个定制 commit，含图标/Tahoma Bold 二进制资源）为源码基线（`sources.tsv` 固定 commit），在它之上叠加本目录升级补丁。因此：

- `winlator-glibc-paths`、`dlls_midimap_*` 在 10.10 上自动跳过（基线树已含等价实现）；
- `win32u-font-grayscale` 仅 ≥11.23；
- 实际叠加件为 dnsapi/user32_Makefile/clipboard/dns-timeout-guard 四件（since=10.10）。

11.x 线不受影响，仍走 wine-mirror tag + manifest 补丁。

另有非补丁的可选构建步骤 `scripts/swap-tahoma-bold.sh`（build.yml 里 `Swap Tahoma Bold font`）：构建期把 `fonts/tahomabd.ttf` 换成 Winlator 在用的字模（从 brunodev85/wine-10.10-custom 公开仓库拉取，sha256 比对、失败软降级绝不阻塞构建）。**该字模许可未声明**，对外发布前自行评估，仓库变量 `USE_WINLATOR_TAHOMA_BOLD=false` 可整体关掉。

各补丁来历与改动细节用 `git log --follow <file>` 追溯（本仓自研调试产物）。基线区间见各行 since/until；4 件 ≥10.10、3 件 ≥11.0、1 件 ≥11.23；升基线（如 12.0）时按下方"升级纪律"收口。

## 二、已收集（候选，未入库）

| 候选 | 来源 | 状态 |
|---|---|---|
| FFmpeg 8.1.1 预编译随包 + winedmo 链接（LD_LIBRARY_PATH） | as14725836/wine-builder | 待真机验证后定媒体栈路线 |
| WinlatorCN 容器模板 pattern 修正（registry Version=win10、win64 模板、termux 路径重写） | as14725836 | 属容器侧，进容器模板清单不进 wine 补丁 |
| 字体两件套（灰度 + Tahoma Bold） | as14725836 | 已落地（见上表 win32u-font-grayscale 与 swap-tahoma-bold），字体实际观感待真机验证 |

## 三、不收（留档防雷）

| 对象 | 原因 |
|---|---|
| Pipetto-crypto/wine arm64ec「ntdll 拒绝非 4K 页」补丁 | fatal_error 硬拒绝（Hangover 约束），Android 16KB 页场景禁移植 |
| Madeira 的补丁集 | GPL-3.0，只可参考思路，代码独立实现 |

## 升级纪律（基线从 11.x → 12.x 时）

1. 先跑一次构建（profile=enhanced），看 `patch-log` 里哪件 SKIPPED/FAILED。
2. 冲突件：能重做的重做补丁（保留原用途），做不了的在 manifest 收 `until` 并记原因。
3. 登记表与补丁同 commit 提交；不许只改文件不改表。
4. proton 线（build-proton.yml）暂无自有补丁（GameNative 底已含），未来补丁按基线=Valve proton 分支做 gating，表里单开一档。
