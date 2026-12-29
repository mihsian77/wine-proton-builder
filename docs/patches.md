# 补丁清单

补丁的分级、适用版本区间和关键性统一登记在 `patches/manifest.tsv`；每次构建实际应用或跳过了哪些补丁，以产物中的 `patch-log.txt` 为准，不在这里写死数量。

## core 档位

`patches/winlator-glibc-paths.patch`

| 文件 | 改动 |
|---|---|
| `server/request.c`、`dlls/ntdll/unix/server.c` | wineserver socket 目录改为 `rootfs/tmp`，`__ANDROID__` 与 `#else` 两个分支都覆盖 |
| `server/unicode.c` | NLS 目录指向 rootfs |
| `dlls/ntdll/unix/server.c` | z 盘默认映射指向 rootfs |

manifest 中该件从 11.0 起生效；10.10 基线树来自 winlator 定制树，已含等价实现，因此在 10.10 构建中按 version_mismatch 跳过。

## Proton 线自有补丁层

Proton 线不复用 glibc Wine 的 `patches/manifest.tsv`，而是使用独立清单 `patches/proton/manifest.tsv`。`scripts/build-proton.sh` 在 configure 完成上游 Android/GE 补丁之后、编译之前调用 `apply-patches.sh --manifest ... --strict` 严格应用；应用明细写入源码目录的 `patch-log-proton.txt`，工作流按架构上传为 `patch-log-proton-<arch>.txt`。

- 不进入 Proton 清单的件：glibc 容器路径补丁 `winlator-glibc-paths.patch` 会改写 wineserver/NLS 路径，与 GameNative 现有 Android 路径逻辑冲突；`ntdll-arena-layout-39bit`、线程中止、剪贴板等已由上游 Android/GE 补丁或上下文覆盖的件也不再重复收录。
- 清单只收在官方 GameNative 与 `The412Banner/proton-wine` GE 分支的 x86_64/arm64ec 树上、在 configure 应用完上游补丁后可零 fuzz 严格命中的通用增强件。
- 中文补丁 `patches/proton/11.0-zh-cn-localization.patch`：修正 `po/zh_CN.po` 里 `Start` 从“起点”改为“开始”，并补齐 IYUV codec / Intel Indeo IYUV codec 两条空翻译；官方与 GE 分支的 `po/zh_CN.po` 相同，补丁以 `until=11.0` 限定在 Proton 11.0 线。
- 严格模式要求上下文精确匹配，避免像允许 fuzz 时那样把与新树重复的函数块打进源码；清单条目均为 `critical=yes`，上游更新导致严格不匹配或文件缺失时直接令构建失败，不会静默少补丁（已等价合入上游而反向匹配成功的记 `ALREADY`）。

## 场景 profile 与补丁边界

| profile | 组成 | 用途 |
|---|---|---|
| `core` | core | 只做容器路径修正，最小可启动集 |
| `enhanced` | core + enhanced | 默认主线（10.10 中文修复线 / 11.23 新修复线） |
| `compat` | core + enhanced + compat | 兼容实验版；放可能影响全局行为、需要单独回归的老客户端补丁（当前为 legacy i386 字体钩子） |
| `decode` | core + enhanced + decode | 完美解码版；媒体补丁面复用 enhanced，winedmo 以 `--with-ffmpeg` 链接随包 FFmpeg 8.1.1 共享库，decode 专有补丁按实测逐件加入 |

完美解码版的边界：主线 enhanced 已包含 GStreamer/MF/QuartZ/EVR/QASF/WMP 等媒体回移补丁；`decode` 档在 enhanced 基础上由 `scripts/build-ffmpeg.sh` 构建 FFmpeg 8.1.1 共享库（`libavcodec.so.62`/`libavformat.so.62`/`libavutil.so.60`），Wine 以 `--with-ffmpeg` 编译 winedmo，并把 FFmpeg 库放进 `lib/wine/x86_64-unix/`，通过 `RUNPATH=$ORIGIN` 解析，避免依赖 rootfs 的 FFmpeg 7.1 ABI。当前 decode 专有补丁仍为空，FFmpeg 构建选项为共享库 + 禁用 avdevice/avfilter/swscale/swresample；无真机播放验证，也不包含额外硬件加速或流媒体协议扩展。`profile=decode` 不应被表述为“完整解码包已验收”。解开 `.whp`/`.wcp` 后可用 `scripts/verify-runtime.sh <目录|包文件> --require-ffmpeg` 抽检 `winedmo.so` 与随包 FFmpeg 的 RUNPATH、NEEDED、SONAME 和 16KB `PT_LOAD` 对齐。

## compat 档位（兼容实验）

`patches/compat/` 目前只有 `kernel32-gdi32-legacy-i386-hooks`（10.10/11.23，critical=no）：i386 下把 `VirtualProtect` 的导出从 `-import` 改为显式转发到 `kernelbase.VirtualProtect`，并给 `gdi32` 的 `CreateFontA/W` 加 `DECLSPEC_HOTPATCH`。解决老客户端临时改写 kernel32 导入跳板页时的兼容问题；因改变导出/热补丁边界，不进入默认主线，只在 `profile=compat` 应用。两版均已编译出 i386 kernel32.dll 与 gdi32 text.o。

## enhanced 档位

`patches/enhanced/` 下由 `patches/manifest.tsv` 登记的主线增强件，含基础增强件（DNS 解析、DNS 超时守护、MIDI 映射、剪贴板、user32 构建适配等）和下面按来源分组的精选回移件。逐件清单与当前适用区间以 manifest 为准。

### 上游精选回移件（enhanced，失败跳过不阻断）

按来源分组，逐件独立可取舍：

- **as14725836 系**：`wmp-siglus-video`（Siglus 引擎内嵌视频）、`evr-reject-unsupported-input`（EVR 黑屏）、`quartz-filtergraph-video-playback`、`mfreadwrite-reader-hang-fix`（galgame 播放/卡死修复）、`winegstreamer-quartz-mp4-h264-aac`、`qcap-smart-tee`、`winmm-legacy-multimedia`（dwproton 系列，仅 1/3 在库）、`ntdll-imopara2-locale-hook`、`ntdll-anon-mmap-alloc-align`、`ntdll-drive-reparse-switch`（盘符 reparse 可关闭，pre-11 口径）、`iphlpapi-ndis-p10`、`server-mapping-free-map-p10`（64 位空闲区下移，适配 box64/FEX）、`ddraw-zink-gdi-playback`（Zink/Turnip 前缓冲走 GDI）
- **lacamar 系**：msvcrt/msvcp 运行时修正、win32u 窗口/菜单/显示模式一组、mshtml 一组、d2d1 共线接合、mfreadwrite dxgi sample、dbghelp/ntdll 防护、`wine-cjk`（CJK 支持）等
- **DroidDeck 系**：`0001-win32u-Avoid-zero-WM_ACTIVATEAPP-lparam-on-first-for`、`ddraw-max-game-ticks`、`multi-process-launcher-x11-fallback`、`winex11-cursor-scale`
- **aresgod70 系（wine10.11 精选回移）**：`backport-10.11-arm64-exec-faults`（ARM64 执行故障按 ESR 上报，bionic 线受益）、`backport-10.11-opengl-memdc-rgb565`、`backport-10.11-mfmediaengine-seek-xvp`、`backport-10.11-mf-thinning-clock`、`backport-10.11-atom-clamp-maxintatom`、`backport-10.11-lresult-return-truncation`（64 位返回值截断）、`backport-10.11-clipboard-format-atom-name`（剪贴板格式名新请求）、`backport-10.11-server-mutex-release-checks`、`backport-10.11-winex11-managed-stackmode`、`backport-10.11-writewatch-execute-write`（exec+write 异常修复）、`backport-10.11-kernelbase-trans-underflow`、`backport-10.11-msvcrt-sh-secure`、`backport-10.11-user32-raw-pointer-stub`
- **as14725836 私货转补丁**（2026-12 新提交，注入器跑树取 diff 后收）：`wmp-log-volume`（WMP 对数音量）、`media-playback-sar-fixes`（mf SAR 有界预取与播放链）、`evr-gl-fence-wait`、`ddraw-gdi-overlay-guard`、`vmr-imagesync-register`、`winegstreamer-videoscale`、`d2d1-stroke-style`、`d2d1-device-context-options`；QASF reader 系列（除 10.10 decoded type guard 变体外）与 EVR 窗口转储件经注入器实证 10.10 无对应布局不适用，留 11.x 线
- **输入与手柄**：`ntdll-dns-resolv-bootstrap`（无 resolv.conf 时 DNS 兜底，路径按 `com.winlator` 布局）、`dinput-gamepad-enum`、`xinput-controller-rework`（Bruno 系手柄/xinput 增量）
- **中文文本**：`notepad-utf8-autodetect`（enhanced，10.10/11.23）：记事本打开无 BOM 文本时先做非 ASCII 判断，再用 `MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS)` 严格校验，合法则按 UTF-8 解码，否则退回 ANSI/GBK；避免中文/日文/韩文混排 UTF-8 文本显示为 CP936 乱码。
- **TLS 兼容**：`ntdll-x86-tls-vector`（enhanced，10.10/11.23）：i386 WoW64 的 TLS vector 多分配 2 个指针头的空间，头 8 字节记录 slot 数，并在扩容/释放路径保持一致；兼容把 TLS slot 0 前 8 字节当 slot 数读取的旧内核/游戏 runtime（如 AdvHD）。思路与实现来自 as14725836，按本仓两版源码树重新验证并编译。
- **地址布局**：`ntdll-arena-layout-39bit`（enhanced，≥11.23）与 `ntdll-arena-layout-39bit-10.10`（10.10–11.22）：针对把 256GB/512GB arena 放在 EXE 上方固定偏移的游戏，在映射映像后扫描三处 `mov imm64`；仅当 arena 末尾超出 `host_addr_space_limit` 且三段布局唯一匹配时按 1/4 缩放，正常 47 位地址空间下不改动。移植自 GameNative `aa20b30`，两版 `virtual.c` 均已编译通过。
- **线程中止**：`ntdll-defer-abort-uninterrupted`（enhanced，≥11.23）与 `-10.10`（10.10–11.22）：每线程记录 `uninterrupted_depth`，server 管道断开或线程被 server 杀死时若处于 uninterrupted section，不立即 `pthread_exit` 带着 `fd_cache_mutex` 退出，而是清零 reply 并返回 `STATUS_THREAD_IS_TERMINATING`；最外层 `server_leave_uninterrupted_section` 解锁并恢复信号掩码后再执行 `abort_thread`。参考 amphora-build/proton-wine `77d6689` 的机制，按两版源码实现并编译通过。

来源均为各自上游仓库的自有提交（LGPL-2.1 wine 衍生），按件登记在 `patches/manifest.tsv`（since=10.10、critical=no，p10 系 until=10.15）。

## 未收录

- esync / fsync：钩子分散在 Proton 基树的 event、semaphore、mutex 等处，只带新文件打进 vanilla 是死代码。vanilla 10+ 自带 ntsync（`dlls/ntdll/unix/sync.c`、`server/inproc_sync.c`，走 `/dev/ntsync`），同步加速走这条线。
- 网络适配器文件适配：依赖外部生成的 adapterinfo，Android 容器不产生该文件，打进包里是死代码。
- 空的 wow64 补丁与无人引用的 nsi 公共头不产生构建产物差异，未包含。
- 媒体补丁：11.18 语境下的 media 专件未整体引入，按 manifest 中的逐件回移和上游 11.23 已有实现处理。


## 2026-12-25 整理：基线收敛与新收编件

- 11.23 基线可直接应用并已顺序验证的通用件：`win32u-virtual-desktop-edid`（虚拟桌面 EDID）、`ntdll-ddag-include-tail`（DDAG Tail 查找）、`win32u-vulkan-swapchain-out-of-date`（swapchain 尺寸不匹配返回 OUT_OF_DATE）。
- 10.10 专用件（`until=10.10` 或 `10.15`，11.23 自动跳过）：`win32u-vulkan-swapchain-out-of-date-10.10`、`quartz-colour-converter`（11.23 上游已含 colorconv）、10.15 媒体回移 `backport-10.15-19-mf-4f38cf7d`、`backport-10.15-20-mf-85bbd702`、`backport-10.15-28-df64bdc1`、`backport-10.15-29-80cb420c-pts-rebase-wine10.10`，以及中文/字体/对齐/QASF 的 10.10 变体。
- 不能再在 11.23 应用或上游已吸收的 10.x 专属件，适用区间统一收敛为 `until=10.15`，避免在 11.23 构建日志里出现无意义的失败跳过。
- `2026_09_26-ntdll-unaligned-shared-sections` 在 11.23 的 `map_image_into_view` 签名从 `filename` 改为 `nt_name`，拆出 11.23 专用变体并修正 FIXME 参数，10.10 原件保留并限制为 10.10 专用。

## 2026-12-26：Box64 预保留表兼容

- `ntdll-preload-info-align`（enhanced，≥11.23；另有 `-10.10` 变体）：11.23 的 `virtual_init` 直接用 64K 粒度登记 `preload_info`；Box64 的合成预保留表首项 size=0x8000，会触发 `set_mem_area_state` 断言。补丁在登记前把范围按 64K 粒度补齐对齐；10.10 的 `virtual_init` 走 `mmap_add_reserved_area`，变体在登记前做同样的 64K 对齐。

## 2026-12-26：中文环境与媒体补全

- `zh-cn-localization`（enhanced，11.23）与 `zh-cn-localization-10.10`：11.23 补齐 `po/zh_CN.po` 中 47 条空翻译（msxml3、vbscript、kernelbase、wscript、iyuv_32），并修正 `Start` 被误译为“起点”的问题（应为“开始”）；10.10 按同一基线补齐其 16 条空翻译并修正 `Start`。
- `wine-cjk` 更新：中文字体替换从宿主字体名改到前缀内/目标 rootfs 自带的 Noto CJK 系列，覆盖宋体、黑体、雅黑、楷体、仿宋及日韩常见字体；不再指向包内不存在的 WenQuanYi、VL Gothic、IPAMincho、Nanum 字体。
- `gen-prefixpack.sh`：wineboot 使用目标用户名 `xuser`，清理构建机用户名/主机名残留；只保留前缀内实际存在的 Noto CJK 字体注册表项，丢弃指向构建机 `/usr/share/fonts` 的死路径；生成时同时复制 Noto Sans CJK 与 Noto Serif CJK（Regular/Bold）。
- `package-proton.sh`：面向 moonlator；清理上游 arm64ec prefixPack 的 `._*`/`.DS_Store` 元数据；统一 `ACP/OEMCP=936`、区域 `0804` 与中文字体替换（moonlator rootfs 的 WenQuanYi Micro Hei）。
- `qasf-compressed-delivery`（enhanced，11.23）与 `qasf-compressed-delivery-10.10`：收编 as147 11.16 变体，QASF 直接输出压缩 ASF 流；10.10 变体仅保留源码改动（测试文件上下文与 11.23 不同，构建本身也不编译测试）。

## 2026-12-28：QASF 解码链后续修复

- `qasf-reader-fixes`（enhanced，≥11.23）：在 `qasf-compressed-delivery` 之上补齐 decoded type guard、top-down RGB32 回退、停止态 seek 延迟到 stream 初始化后提交、native wmvcore 检测与 PCM 音频 EarlyDataDelivery；来源为 as14725836 的 `apply_qasf_decoded_types.py` / `apply_qasf_reader_fixes.py`（含 DWProton 29117061 系列机制）。
- `qasf-decoded-type-guard-10.10`（enhanced，10.10）：10.10 变体只收 decoded type guard；10.10 的 QASF reader 仍是 stub seek 回调，缺少 11.x reader 修复的上下文，因此只收 decoded type guard。
- `winegstreamer-video-sample-types`（enhanced，10.10+）：修正 quartz 视频样本的 `bFixedSizeSamples` / `bTemporalCompression` 与 `lSampleSize = biSizeImage` 声明；来源 as14725836 的 `apply_video_sample_types.py`（DWProton e0eb7ad/67c5b5d）。
- 验证边界：三条补丁已在 10.10/11.23 干净树按 manifest 顺序通过零 fuzz 应用测试，并通过 10.10/11.23 enhanced 构建；真机 WMV/ASF 播放仍待验证。

## 2026-12-28：中文界面术语与构建校验

- `zh-cn-localization`（10.10 / 11.23）与 `proton/11.0-zh-cn-localization`：将 `winecfg` 的 `Libraries` 从「函数库」修为「库」、`Graphics` 从「显示」修为「图形」；Proton 侧同时保留 `Start`→「开始」与 IYUV 空翻译补全。
- `scripts/check-zh-cn.sh`：校验 `po/zh_CN.po` 的 `msgfmt --check` 与关键术语，校验内置 PE 是否包含中文记事本资源；`scripts/build-proton.sh` 启用 gettext 并在构建后检查 `po/zh_CN.mo` 与 PE 资源，避免内置程序退回全英文。

## 2026-12-29：严格模式内核修正与独立通用修复收编

- `dlls_dnsapi_libresolv.c.patch`：把 `<arpa/inet.h>` 引入移到 resolv.h 与 netdb.h 两组条件包含之间，避开 10.10/11.23 在 `#define WIN32_NO_STATUS` 上的上下文差异；10.10 与 11.23 干净树全 manifest `--strict`（`--fuzz=0`）均通过。
- 来源 `limeygithub22/wine-10.10-winlator` 的 `xp-shell` 分支：只收不依赖 XP 壳层与 Zune 主题的独立通用修复，XP shell 框架、ShellStyle 资源、外部 shell 钩子和 Zune 主题不进入本仓补丁层。
  - `ntdll-file-basic-information-attrs.patch`（10.10+，critical=no）：`FileBasicInformation` 的 `FileAttributes` 为 0 时保留现有文件属性，不再误清隐藏/只读位。
  - `winmm-playsound-env-expansion.patch`（10.10+，critical=no）：`PlaySound` 路径展开环境变量，并对无路径分隔符的文件名回退到 Windows `Media` 目录，兼容 Windows 声音方案注册表写法。
  - `uxtheme-scrollbar-disabled-arrows.patch`（10.10+，critical=no）：主题滚动条按 `ESB_DISABLE_*` 分别显示禁用箭头；`SetWindowTheme(hwnd, L"", L"")` 可关闭单窗口视觉样式。
  - `uxtheme-image-load-lock.patch`（10.10+，critical=no）：为 uxtheme 位图缓存加载与绘制增加临界区，避免多线程绘制同一主题资源时的竞态。
  - `uxtheme-syscolor-and-null-dc.patch`（10.10+，critical=no）：`GetThemeSysColor` 按 `TMT_FIRSTCOLOR + iColorID` 查找主题颜色；`GetThemeFont` 允许 `hdc == NULL` 时使用屏幕 DC。
  - `uxtheme-theme-font-metrics.patch`（10.10+，critical=no）：非客户区主题字体按像素高度应用，字体属性解析支持空格分隔的 `Bold Italic` 写法。
- 以上六件来自 `xp-shell` 提交 `717a7ee`、`3e4329e`、`e289606`、`cb130ff`、`9d34c66`、`bb0a897`，均已在 10.10 与 11.23 干净树按 manifest 顺序通过 `--strict` 应用，并在两版本地编出 `uxtheme.dll`、`winmm.dll`、`ntdll.dll`/`ntdll.so`（i386/x86_64）；`RegisterShellHookWindow` 仅写属性且不派发 Shell 钩子消息，`SetSysColorsTemp` 与 Dock Station stub 语义有限，未收编。

## 2026-12-29：WinRunner 字体回退链

- `wine-cjk`（10.10 / 11.23）：26 条 `HKCU\Software\Wine\Fonts\Replacements` 由单值 Noto 名改为 `REG_MULTI_SZ` 多候选链（对应区域 Noto Serif/Sans CJK → 其他区域 Noto Sans CJK → Noto Sans SC/TC/JP/KR → WenQuanYi Micro Hei → Droid Sans Fallback）。WinRunner rootfs 的 `/usr/share/fonts` 为空、`etc/fonts/fonts.conf` 仅追加扫描 `/system/fonts`，且不同厂商的 CJK 字体族名不统一；Wine 的 `load_gdi_font_replacements()` 会对多字符串逐项调用 `add_family_replacement()` 直到命中可用字体，避免硬编码单一 Noto 族名在无该字体的设备上静默跳过。
- 验证：在旧 11.23 运行树替换生成的 `wine.inf` 后执行 `wineboot`，`user.reg` 写入 `str(7)`（`REG_MULTI_SZ`）且每键保留完整候选链；用仅暴露 Droid Sans Fallback 的自定义 fontconfig 启动 `wine notepad`，`+font` 日志显示各别名依次跳过缺失候选并命中 `Droid Sans Fallback`。真机字形渲染仍属未验证项。

## 2026-12-29：WinRunner 归档校验

- `scripts/verify-runtime.sh`：扩展支持 `.tar.xz`/`.txz`/`.wcp.xz`/`.tar.zst`/`.tzst`/`.whp`/`.wcp`/`.zip` 与解包目录（zstd 优先用 CLI，缺失时回退 Python `zstandard`）；新增 `--winrunner <版本>` 校验单一顶层 `wine-<版本>/`、仅含 `bin/lib/share`、`share/wine/wine.inf`、64 位 ELF `bin/wine`、必需的 `com.moon.win` 替换与无 `com.winlator`、`prefixPack*`、`.DS_Store`/`._*` 残留；`winedmo.so` 仅在链接 FFmpeg 8 或传 `--require-ffmpeg` 时强制 `RUNPATH=$ORIGIN`。`build.yml` 在打包后执行该校验，`decode` 档追加 `--require-ffmpeg`。
