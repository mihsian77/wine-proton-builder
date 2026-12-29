# patches — 补丁登记与分级

所有进构建的补丁必须先在 `manifest.tsv` 登记（file / tier / since / until / critical），
构建用 `scripts/apply-patches.sh` 按表应用，每件补丁的落账状态见构建产物 `patch-log-<ver>.txt`。
新增、停用、改基线区间都必须同步改 `manifest.tsv` 和本表。

## 分级语义

- **core**：任何 profile 都打（路径修正这类底座补丁）。
- **enhanced**：所有增强档的公共基线（`enhanced`、`compat`、`decode` 都打）。
- **compat**：仅 `profile=compat` 追加（兼容实验档）。
- **decode**：仅 `profile=decode` 追加（完美解码档扩展位；当前尚无条目，FFmpeg 8 ABI 运行库打包待接入）。
- **critical=yes**：应用失败 = 构建失败。关键补丁跳过=失败，上游上下文变了就去修补丁，不许静默丢。
- **critical=no**：应用失败记 SKIPPED 跳过（留给实验性补丁用）。
- **since/until**：适用 wine 基线区间（含端点，空 until=无上界），不匹配记 `SKIPPED|version_mismatch`。

profile 组合：`core` = core；`enhanced`（主线）= core + enhanced；`compat` = core + enhanced + compat；`decode` = core + enhanced + decode。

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
| ntdll-preload-info-align.patch | enhanced | ≥11.23 | no | preload_info 未按 64K 粒度对齐时补齐对齐（兼容 Box64 合成预保留表） |
| ntdll-preload-info-align-10.10.patch | enhanced | 10.10 | no | 同上，10.10 的 `mmap_add_reserved_area` 路径 |
| win32u-font-grayscale-10.10.patch | enhanced | 10.10 | no | 同上，10.10 的 `is_subpixel_rendering_enabled` 变体 |
| qasf-compressed-delivery-10.10.patch | enhanced | 10.10 | no | QASF 直接输出压缩 ASF 流（10.10 源码变体） |
| zh-cn-localization-10.10.patch | enhanced | 10.10 | no | 完成 10.10 版 zh_CN.po 的 16 条空翻译，并修正 Start 误译 |
| notepad-utf8-autodetect.patch | enhanced | ≥10.10 | no | 记事本自动识别严格合法的 UTF-8 无 BOM 文本（兼容中日韩混排） |
| ntdll-x86-tls-vector.patch | enhanced | ≥10.10 | no | i386 WoW64 TLS vector 前保留 2 个指针头并写入 count，兼容读取 slot 0 前 8 字节的旧 runtime（思路参考 as14725836） |
| ntdll-arena-layout-39bit.patch | enhanced | ≥11.23 | no | 宿主地址空间不足 768GB 时缩放游戏 EXE 内 arena 立即数布局（GameNative aa20b30） |
| ntdll-arena-layout-39bit-10.10.patch | enhanced | 10.10–11.22 | no | 上件的 10.10 签名变体（`map_image_into_view` 的 `filename` 参数） |
| ntdll-defer-abort-uninterrupted.patch | enhanced | ≥11.23 | no | server 连接断开时若处于 uninterrupted section，先返回 `STATUS_THREAD_IS_TERMINATING` 并清零 reply，待最外层离开后解锁/恢复信号掩码再 abort |
| ntdll-defer-abort-uninterrupted-10.10.patch | enhanced | 10.10–11.22 | no | 上件的 10.10 变体（10.10 的 server.c 签名差异） |

## 兼容实验档（patches/compat/）

仅 `profile=compat` 应用；用于可能影响全局行为、需要单独回归的旧客户端兼容件。

| 补丁 | 档 | 基线 | 关键 | 用途 |
|---|---|---|---|---|
| kernel32-gdi32-legacy-i386-hooks.patch | compat | ≥10.10 | no | legacy i386 客户端兼容：`VirtualProtect` 在 i386 直转 `kernelbase.VirtualProtect` 并保留非 i386 导入；`CreateFontA/W` 加 `DECLSPEC_HOTPATCH`，避免复制热补丁前导指令破坏栈对齐（DWProton b1b81898/d96411cb） |

## 10.10 上游回移件（aresgod70 来源）

从 `aresgod70/wine-10.10-custom`（LGPL-2.1 系 wine 上游代码回移）挑出的净增件，全部 since=10.10 until=10.10（10.11/10.12 已吸收的上游改动，11.x 线不打）：

| 文件 | 内容 |
|---|---|
| backport-ir50_32-fixes.patch | ir50_32 Indeo5 解码修复九件合集（RGB565/错误码/尺寸校验），老游戏视频 |
| backport-cfgmgr32-mapcr.patch | cfgmgr32 CM_MapCrToWin32Err 实现 |
| backport-10.12-media.patch | winegstreamer/mf/mp3dmod/dsound/winepulse 媒体栈批量回移 |
| mmdevapi-audio-session.patch | mmdevapi AudioSessionNotification 音频会话通知 |
| backport-misc-ole-quartz-esync.patch | olepicture/quartz presenter/esync 小修（须排在 media 件之后） |
| gdiplus-clip.patch | gdiplus 可见区域裁剪修正 |

未纳入的变更：ir50 测试件含二进制测试数据移动，GNU patch 管线打不了，跳过；rtworkq/ntdll 线程池测试件无配对修复，跳过；gamepad 件与 Bruno 手柄栈重复；configure.lineno 生成物、.vscode 杂项剔除。

## 10.10 基线说明

wine-10.10 构建**不走 wine-mirror 官方 tag**，直接以 `brunodev85/wine-10.10-custom`（官方 winlator 定制树，48 个定制 commit，含图标/Tahoma Bold 二进制资源）为源码基线（`sources.tsv` 固定 commit），在它之上叠加本目录升级补丁。因此：

- `winlator-glibc-paths`、`dlls_midimap_*` 在 10.10 上自动跳过（基线树已含等价实现）；
- `win32u-font-grayscale` 的 11.23 版用于 11.x；10.10 使用 `win32u-font-grayscale-10.10`。
- 实际叠加件为 dnsapi/user32_Makefile/clipboard/dns-timeout-guard 四件（since=10.10）。

11.x 线不受影响，仍走 wine-mirror tag + manifest 补丁。

另有非补丁的可选构建步骤 `scripts/swap-tahoma-bold.sh`（build.yml 里 `Swap Tahoma Bold font`）：构建期把 `fonts/tahomabd.ttf` 换成 Winlator 在用的字模（从 brunodev85/wine-10.10-custom 公开仓库拉取，sha256 比对、失败软降级绝不阻塞构建）。**该字模许可未声明，默认关闭**；需要时把仓库变量 `USE_WINLATOR_TAHOMA_BOLD=true` 打开。

各补丁来历与改动细节可用 `git log --follow <file>` 查看。基线区间见各行 since/until。

## 10.10 的 10.15 媒体回移（enhanced）

从 as14725836/wine10.15 选取并验证的组件补丁；全部 `enhanced`、`critical=no`、`since=10.10`、`until=10.10`（10.15 上游已含，避免 11.x 线重复），按 manifest 顺序应用。其中 AVI ARGB32、AVI 自底向上与 MPEG-1 codec data 三件在原 10.15 树依赖不同上下文，已重定位到 10.10 对应函数；mfsrcsnk SetRate 件改用本仓专用 source work_queue。

| 补丁 | 档 | 基线 | 关键 | 用途 |
|---|---|---|---|---|
| backport-10.15-01-d8646199.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer WMSyncReader 采样失败返回 NS_E_NO_MORE_SAMPLES |
| backport-10.15-02-39ce1f5c.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer AVI 32bpp 增加 ARGB32 格式协商（已重定位到 AVI splitter） |
| backport-10.15-03-0021-winepulse-recover-wrapped-long-run-timing-gaps.patch | enhanced | 10.10 | no | 10.15 回移：winepulse 欠载后重置 started 状态 |
| backport-10.15-03-d0bd65b0.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer AVI RGB 统一自底向上输出（已重定位到 AVI splitter） |
| backport-10.15-03-wg-300079ac.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer DMO 数据不足时返回 S_FALSE |
| backport-10.15-04-0024-mf-call-sample-grabber-callback-outside-sink-lock.patch | enhanced | 10.10 | no | 10.15 回移：mf sample grabber 回调移出 sink 锁 |
| backport-10.15-05-0027-qasf-decommit-allocators-before-stopping-reader.patch | enhanced | 10.10 | no | 10.15 回移：qasf 异步 reader 停流前先 decommit 分配器 |
| backport-10.15-05-60d5afc9.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer 仅在 SetOutputType 成功后切换 DMO 输出类型 |
| backport-10.15-05-mfsrcsnk-de7e5c41.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk 提取 DEFINE_MF_ASYNC_PARAMS 宏 |
| backport-10.15-06-0031-mfmediaengine-honor-autoplay-on-load.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine Load 时遵守 autoplay |
| backport-10.15-06-8e555d72.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer SetOutputProps 失败路径补读线程等待 |
| backport-10.15-06-mfsrcsnk-510defb0.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk 抽出 media_source_request_stream_sample |
| backport-10.15-07-0037-mfmediaengine-report-live-ranges-correctly.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 直播源 range 兼容上报 |
| backport-10.15-07-0fb1762b.patch | enhanced | 10.10 | no | 10.15 回移：修复 wma decoder DMO SetOutputType |
| backport-10.15-07-mfsrcsnk-ef0c506d.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk 窥视 stream token 不消费 |
| backport-10.15-08-0038-mfmediaengine-bridge-cross-device-video-frames.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 跨设备视频帧桥接 |
| backport-10.15-08-da244ee6.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer 实现 media_object_Get{Input,Output}CurrentType |
| backport-10.15-09-0039-mfmediaengine-bridge-live-video-frames.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 系统内存视频帧直传 |
| backport-10.15-10-0045-mfmediaengine-read-media-type-stream-attributes.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 读取 media type 流属性 |
| backport-10.15-10-mfsrcsnk-6da2b713.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk SetRate 改异步（改用 source work_queue） |
| backport-10.15-11-0046-mfmediaengine-implement-stream-selection-query.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 实现流选择查询 |
| backport-10.15-11-de11bd29.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer 拒绝错误 formattype 的 WMA DMO 输出类型 |
| backport-10.15-11-mfreadwrite-e770966e.patch | enhanced | 10.10 | no | 10.15 回移：mfreadwrite writer 结构增加 attributes 成员 |
| backport-10.15-12-bce2756e.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer 拒绝声道数不一致的 WMA SetOutput |
| backport-10.15-12-mfreadwrite-5798d89b.patch | enhanced | 10.10 | no | 10.15 回移：mfreadwrite 为 stream 增加 converter transform |
| backport-10.15-14-0050-mfmediaengine-use-system-memory-for-live-video.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 直播视频使用系统内存 sink |
| backport-10.15-14-aeedb17f.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer resampler SetInputType 不清输出类型 |
| backport-10.15-14-mfreadwrite-c76796b6.patch | enhanced | 10.10 | no | 10.15 回移：mfreadwrite 实现 IMFSinkWriterEx |
| backport-10.15-13-mfreadwrite-800d3294.patch | enhanced | 10.10 | no | 10.15 回移：mfreadwrite 实现 sink_writer_SetInputMediaType（须排在 IMFSinkWriterEx 后） |
| backport-10.15-15-bf444265.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer resampler SetInputType 支持空类型 |
| backport-10.15-15-mfmediaengine-5ca2c743.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine SAR 会话 ID 用随机 GUID |
| backport-10.15-16-0056-rtworkq-release-completed-serial-work-items.patch | enhanced | 10.10 | no | 10.15 回移：rtworkq 释放已完成的串行工作项 |
| backport-10.15-16-79cf2852.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer resampler SetOutputType 支持空类型 |
| backport-10.15-16-mfmediaengine-4424062e.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine 音量改按 stream 生效 |
| backport-10.15-17-mfmediaengine-995bc46b.patch | enhanced | 10.10 | no | 10.15 回移：mfmediaengine TransferVideoFrame 支持 IWICBitmap |
| backport-10.15-18-mf-12e77160.patch | enhanced | 10.10 | no | 10.15 回移：mf 服务缺失时返回 E_NOINTERFACE |
| backport-10.15-19-534b8a3f.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer ProcessOutput 返回 S_FALSE 时修正 buffer 信息 |
| backport-10.15-20-24e09df9.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer 修复复制错误 buffer |
| backport-10.15-21-63d79461.patch | enhanced | 10.10 | no | 10.15 回移：quartz_transform seek 时刷新 wg_transform 缓冲 |
| backport-10.15-22-c16f1149.patch | enhanced | 10.10 | no | 10.15 回移：winegstreamer MPEG-1 codec data 传给 GStreamer 解码器（已重定位 10.10 落点） |
| backport-10.15-23-a9df0234.patch | enhanced | 10.10 | no | 10.15 回移：提高 MPEG 视频输出缓冲数，修 seek 后卡住 |
| backport-10.15-24-42b8735a.patch | enhanced | 10.10 | no | 10.15 回移：wg_parser 把 videoconvert 放在 deinterlace 前 |
| backport-10.15-26-3f5e40dc.patch | enhanced | 10.10 | no | 10.15 回移：video processor 不设 preferred size |
| backport-10.15-27-c4f70c7d.patch | enhanced | 10.10 | no | 10.15 回移：wg_parser 初始化确保每流有缓冲或初始 gap |
| backport-10.15-mf4fix-2720651b.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk EOP 后保持 running 状态 |
| backport-10.15-mf4fix-7e70075f.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk 绝对字节流 seek 用 SetCurrentPosition |
| backport-10.15-mf4fix-d2d8fb11.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk Shutdown 时释放 source stream |
| backport-10.15-mf4fix-fe1911df.patch | enhanced | 10.10 | no | 10.15 回移：mfsrcsnk 忽略不支持的流媒体类型 |

## 基线升级（11.x → 12.x）

1. 先跑一次构建（profile=enhanced），看 `patch-log` 里哪件 SKIPPED/FAILED。
2. 冲突件：能重做的重做补丁（保留原用途），做不了的在 manifest 设置 `until` 并记原因。
3. 登记表与补丁同 commit 提交；不许只改文件不改表。
4. proton 线（build-proton.yml）当前无自有补丁；新增补丁时按 Valve proton 分支基线单独登记。


## 2026-12-25 收编记录

- 新入库：`win32u-virtual-desktop-edid`、`ntdll-ddag-include-tail`、`win32u-vulkan-swapchain-out-of-date`（11.x 上下文）、`win32u-vulkan-swapchain-out-of-date-10.10`、`quartz-colour-converter`、以及 4 件 10.15 媒体回移（`backport-10.15-19-mf-4f38cf7d`、`20-mf-85bbd702`、`28-df64bdc1`、`29-80cb420c-pts-rebase-wine10.10`）。
- 11.23 上逐件干跑与顺序应用均通过；10.x 专属件已收敛到 `until=10.10/10.15`，11.23 构建不再产生失败跳过。

## 2026-12-26 收编记录

- `zh-cn-localization`（enhanced，11.23）与 `zh-cn-localization-10.10`：分别补齐 11.23 的 47 条 / 10.10 的 16 条空翻译，并修正 `Start` 误译“起点”→“开始”。
- `wine-cjk`（enhanced，11.23）与 `wine-cjk-10.10`（enhanced，10.10）：字体替换表改用 Noto Sans/Serif CJK，按基线拆成两份。
- `qasf-compressed-delivery`（enhanced，11.23）与 `qasf-compressed-delivery-10.10`：收编 as147 11.16 变体，QASF 直接输出压缩 ASF 流。

## 2026-12-29 收编记录

来源 `limeygithub22/wine-10.10-winlator` `xp-shell` 分支的独立通用修复（不依赖 XP 壳层本体，均 since=10.10、critical=no，10.10/11.23 严格应用通过）：

| 补丁 | 档 | 基线 | 关键 | 用途 |
|---|---|---|---|---|
| ntdll-file-basic-information-attrs.patch | enhanced | ≥10.10 | no | FileBasicInformation 的 FileAttributes 为 0 时保留原属性 |
| winmm-playsound-env-expansion.patch | enhanced | ≥10.10 | no | PlaySound 展开环境变量并回退 Windows Media 目录 |
| uxtheme-scrollbar-disabled-arrows.patch | enhanced | ≥10.10 | no | 主题滚动条独立禁用箭头；空 SetWindowTheme 关闭单窗口主题 |
| uxtheme-image-load-lock.patch | enhanced | ≥10.10 | no | 主题位图缓存加载与绘制跨线程串行化 |
| uxtheme-syscolor-and-null-dc.patch | enhanced | ≥10.10 | no | 系统色索引映射；GetThemeFont 支持空 DC |
| uxtheme-theme-font-metrics.patch | enhanced | ≥10.10 | no | 主题字体按像素高度应用并解析空格分隔属性 |

- `wine-cjk` 与 `wine-cjk-10.10`：字体替换值改为 `REG_MULTI_SZ` 多候选回退链（Noto Serif/Sans CJK 各区域、Noto Sans SC/TC/JP/KR、WenQuanYi Micro Hei、Droid Sans Fallback），Wine 按顺序取第一个实际可用字体，适配 WinRunner rootfs 不内置 CJK 字体、依赖 Android `/system/fonts` 的情况；两版补丁在各自真实基线零 fuzz 应用通过。
