# 补丁清单

## 内置补丁

`patches/winlator-glibc-paths.patch`

| 文件 | 改动 |
|---|---|
| `server/request.c`、`dlls/ntdll/unix/server.c` | wineserver socket 目录改为 `rootfs/tmp`，`__ANDROID__` 与 `#else` 两个分支都覆盖 |
| `server/unicode.c` | NLS 目录指向 rootfs |
| `dlls/ntdll/unix/server.c` | z 盘默认映射指向 rootfs |

10.x/11.x 主线全版本 dry-run 通过，最近一版实测 socket 目录落在 rootfs/tmp。

## enhanced 档位

`patches/enhanced/`，6 件，主线全版本 dry-run 干净，最近一版编译与运行验证通过。

| 补丁 | 作用 |
|---|---|
| `dlls_dnsapi_libresolv.c.patch` | dnsapi 走 libresolv |
| `dns-timeout-guard.patch` | DNS 解析修正 |
| `dlls_midimap_midimap.c.patch`、`dlls_midimap_Makefile.in.patch` | MIDI 映射 |
| `dlls_win32u_clipboard.c.patch` | 剪贴板 |
| `dlls_user32_Makefile.in.patch` | user32 构建适配 |

### 上游精选回移件（enhanced，失败跳过不阻断）

按来源分组，逐件独立可取舍：

- **as14725836 系**：`wmp-siglus-video`（Siglus 引擎内嵌视频）、`evr-reject-unsupported-input`（EVR 黑屏）、`quartz-filtergraph-video-playback`、`mfreadwrite-reader-hang-fix`（galgame 播放/卡死修复）、`winegstreamer-quartz-mp4-h264-aac`、`qcap-smart-tee`、`winmm-legacy-multimedia`（dwproton 系列，仅 1/3 在库）、`ntdll-imopara2-locale-hook`、`ntdll-anon-mmap-alloc-align`、`ntdll-drive-reparse-switch`（盘符 reparse 可关闭，pre-11 口径）、`iphlpapi-ndis-p10`、`server-mapping-free-map-p10`（64 位空闲区下移，适配 box64/FEX）、`ddraw-zink-gdi-playback`（Zink/Turnip 前缓冲走 GDI）
- **lacamar 系**：msvcrt/msvcp 运行时修正、win32u 窗口/菜单/显示模式一组、mshtml 一组、d2d1 共线接合、mfreadwrite dxgi sample、dbghelp/ntdll 防护、`wine-cjk`（CJK 支持）等
- **DroidDeck 系**：`0001-win32u-Avoid-zero-WM_ACTIVATEAPP-lparam-on-first-for`、`ddraw-max-game-ticks`、`multi-process-launcher-x11-fallback`、`winex11-cursor-scale`
- **aresgod70 系（wine10.11 精选回移）**：`backport-10.11-arm64-exec-faults`（ARM64 执行故障按 ESR 上报，bionic 线受益）、`backport-10.11-opengl-memdc-rgb565`、`backport-10.11-mfmediaengine-seek-xvp`、`backport-10.11-mf-thinning-clock`、`backport-10.11-atom-clamp-maxintatom`、`backport-10.11-lresult-return-truncation`（64 位返回值截断）、`backport-10.11-clipboard-format-atom-name`（剪贴板格式名新请求）、`backport-10.11-server-mutex-release-checks`、`backport-10.11-winex11-managed-stackmode`、`backport-10.11-writewatch-execute-write`（exec+write 异常修复）、`backport-10.11-kernelbase-trans-underflow`、`backport-10.11-msvcrt-sh-secure`、`backport-10.11-user32-raw-pointer-stub`；unix 路径重构系列与 cfgmgr32 设备接口属性件（依赖 setupapi 后续实现）暂缓，留 10.10-plus 路线
- **as14725836 私货转补丁**（2026-12 新提交，注入器跑树取 diff 后收）：`wmp-log-volume`（WMP 对数音量）、`media-playback-sar-fixes`（mf SAR 有界预取与播放链）、`evr-gl-fence-wait`、`ddraw-gdi-overlay-guard`、`vmr-imagesync-register`、`winegstreamer-videoscale`、`d2d1-stroke-style`、`d2d1-device-context-options`；QASF reader 系列与 EVR 窗口转储件经注入器实证 10.10 无对应布局不适用，留 11.x 线
- **补收批**：`ntdll-dns-resolv-bootstrap`（无 resolv.conf 时 DNS 兜底，路径按 `com.winlator` 布局）、`dinput-gamepad-enum`、`xinput-controller-rework`（Bruno 系手柄/xinput 增量）

来源均为各自上游仓库的自有提交（LGPL-2.1 wine 衍生），按件登记在 `patches/manifest.tsv`（since=10.10、critical=no，p10 系 until=10.15）。

## 未收录

- esync / fsync：钩子分散在 Proton 基树的 event、semaphore、mutex 等处，只带新文件打进 vanilla 是死代码。vanilla 10+ 自带 ntsync（`dlls/ntdll/unix/sync.c`、`server/inproc_sync.c`，走 `/dev/ntsync`），同步加速走这条线。
- 网络适配器文件适配：依赖外部生成的 adapterinfo，Winlator 不产生该文件，打进包里是死代码。
- 空的 wow64 补丁与无人引用的 nsi 公共头：不产生任何构建产物差异，已移除。
- 媒体补丁：语境集中在 11.18 一带，和最新小版本有偏移，单独做 11.18 起的 media 变体，不混进通用档位。
