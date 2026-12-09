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
| winlator-glibc-paths.patch | core | ≥11.0 | yes | Android/Winlator 容器路径修正（ntdll/unix/server.c、server、unicode 的 com.winlator 路径） |
| dlls_dnsapi_libresolv.c.patch | enhanced | ≥11.0 | yes | dnsapi 走 resolv.conf 解析（容器内 DNS 兼容） |
| dlls_midimap_Makefile.in.patch | enhanced | ≥11.0 | yes | midimap 链接 ws2_32（与下一行同组） |
| dlls_midimap_midimap.c.patch | enhanced | ≥11.0 | yes | MIDI mapper 修正 |
| dlls_user32_Makefile.in.patch | enhanced | ≥11.0 | yes | user32 构建依赖修正 |
| dlls_win32u_clipboard.c.patch | enhanced | ≥11.0 | yes | 剪贴板格式查询修正（NtUserIsClipboardFormatAvailable） |
| dns-timeout-guard.patch | enhanced | ≥11.0 | yes | ntdll loader 初始化 DNS 配置，防解析超时挂死 |

各补丁来历与改动细节用 `git log --follow <file>` 追溯（本仓自研调试产物）。基线区间目前全部 ≥11.0 无上界；升基线（如 12.0）时按下方"升级纪律"收口。

## 二、已收集（候选，未入库）

| 候选 | 来源 | 状态 |
|---|---|---|
| 字体两件套（Tahoma Bold 替换默认开 + win32u 灰度抗锯齿保 hinting） | as14725836/wine-builder | 许可待核，核完再定移植方式 |
| FFmpeg 8.1.1 预编译随包 + winedmo 链接（LD_LIBRARY_PATH） | as14725836/wine-builder | 待真机验证后定媒体栈路线 |
| WinlatorCN 容器模板 pattern 修正（registry Version=win10、win64 模板、termux 路径重写） | as14725836 | 属容器侧，进容器模板清单不进 wine 补丁 |
| 补丁按基线 gating / sync 上游源工作流 | as14725836 / GameNative | 已落成本仓 manifest + apply-patches.sh |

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
