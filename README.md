# wine-proton-builder

面向 moonlator 与 WinRunner 的 Wine / Proton 自动构建仓库。从上游源码与 tag 出发编译，产出可直接导入的运行时包；Release 正文记录上游来源、更新摘要与补丁清单。

## 产物

| 资产 | 格式 | 目标 | 架构 |
|---|---|---|---|
| `wine-<版本>-x86_64.tar.xz` | XZ tar 自定义 Wine 归档（顶层 `wine-<版本>/`） | mihsian77/WinRunner | x86_64（Box64） |
| `proton-<版本>-<架构>.wcp` | WCP（zstd，profile type=Proton） | mihsian77/moonlator | x86_64 / arm64ec |
| `proton-wine-<版本>-<架构>.wcp.xz` | WCP（xz，profile type=Wine） | mihsian77/moonlator | x86_64 / arm64ec |

说明：

- WinRunner（mihsian77/WinRunner，applicationId `com.moon.win`）使用 glibc rootfs + Box64；在设置 → Install Wine 中导入 `.tar.xz`，解包后由 `wine --version` 识别版本，首次启动时自行执行 wineboot 生成前缀与 container-pattern，不依赖 `prefixPack`。
- WinRunner 包内为 PE 侧 i386 + x86_64（WOW64）与 x86_64 unix 库，NLS 中文资源随 PE 编入；unix 库按 16KB 页对齐。打包时把 `com.winlator` 等长替换为 `com.moon.win`，使 wineserver/ntdll 的 rootfs 路径落到 WinRunner 数据目录。
- moonlator（mihsian77/moonlator，基于 SkyNetEmu）是 bionic 运行器（x86_64 走 Box64，arm64ec 走 FEXCore），通过 Contents 或本地文件导入 `.wcp` / `.wcp.xz`。`profile.json` 的 `versionName` 带架构后缀（如 `11.0-3-arm64ec`），与 moonlator 的 WineInfo 命名规则对齐。
- Proton 的 prefix 来自上游 prefixPack，打包时清理 macOS 元数据并统一简体中文代码页、区域和字体替换；字体替换目标改为 moonlator rootfs 自带的 WenQuanYi Micro Hei（`Z:\usr\share\fonts\truetype\wqy\wqy-microhei.ttc`）。
- 旧服务对象 WinlatorCN（`hostei33/winlator-cn`，`.whp`）与 Winlator-Ludashi（`StevenMXZ/Winlator-Ludashi`，`.wcp`）降为历史对照；`package-whp.sh` 保留用于手工打旧格式，默认工作流不再产出。
- Wine Release 附 `SHA256SUMS.txt` 与 `patch-log.txt`；Proton 包附 `SHA256SUMS.txt` 与 `build-meta-<arch>.txt`，Actions 另存各架构 `patch-log-proton-<arch>.txt`。

## 补丁

- `patches/winlator-glibc-paths.patch`：路径修正。glibc 环境下 wineserver socket 目录与 NLS 路径指向容器 rootfs，z 盘映射 rootfs；补丁文本以 `com.winlator` 为锚点，WinRunner 打包阶段等长替换为 `com.moon.win`。
- `patches/enhanced/`：主线增强补丁集，逐件独立、按 manifest 的基线区间应用，详见 `docs/patches.md` 与 `patches/manifest.tsv`。
- `patches/compat/`：兼容实验档追加补丁（仅 `profile=compat` 应用，非默认主线）。
- `patches/proton/`：Proton 线独立补丁清单（`patches/proton/manifest.tsv`），在 configure 阶段上游 Android/GE 补丁之后、build 之前以零 fuzz 严格应用；包含跨官方 GameNative 与 proton-GE 分支验证过的增强件和 Proton 11.0 中文翻译补丁，不混入 glibc 专用 core 补丁。
- 补丁分级、适用版本区间和 critical 标记统一登记在 `patches/manifest.tsv`（Proton 线为 `patches/proton/manifest.tsv`），每次构建实际应用或跳过的明细以 `patch-log.txt` / `patch-log-proton.txt` 为准。

## 可选运行库包

`scripts/make-extras-pack.sh` 生成独立的 `wine-runtime-extras.zip`（Wine Mono、Wine Gecko、VC++ 2015–2022、DirectX 9），不随 Wine/Proton 运行时包打包，也不改动 Wine 构建；组件版本、固定 SHA-256、安装方式与验证范围见 `docs/extras-pack.md`。

## 构建

两条线，各自独立工作流。

**glibc 线**（Wine 基线直编，`sources.tsv` 有映射时走指定树与提交）：GitHub Actions → Build Wine

| 输入 | 说明 |
|---|---|
| versions | Wine 版本号，逗号分隔可多版本并行构建（如 `10.10,11.23`）；未映射版本走上游 tag `wine-<ver>` |
| profile | core：仅路径修正；enhanced：增强主线；compat：enhanced + legacy i386 兼容；decode：enhanced + 解码扩展（winedmo 以 `--with-ffmpeg` 链接随包 FFmpeg 8.1.1 共享库） |
| publish | 构建成功后发布 Release |
| prerelease | 预发布标记（自动构建、未经真机验证时使用） |

多版本会按 `versions` 列表生成矩阵，每个版本在独立 runner 上并行构建。Build Wine 使用 ccache 缓存编译结果（按版本、profile 和补丁/构建脚本哈希区分），重复构建同一组合时跳过未变化的编译单元；编译线程数取 runner 的 `nproc`。

**bionic 线**（官方 GameNative/proton-wine；proton-GE 分支走同布局的 Android bionic 移植分支）：GitHub Actions → Build Proton
- `source_repo` 默认 `GameNative/proton-wine`；proton-GE 线填 `The412Banner/proton-wine` + `ref=proton_11.14-GE`（GE 补丁移植到 GameNative bionic 布局的现成分支，官方 GameNative 线不受影响）
- 两条 Proton 线共用 `patches/proton/manifest.tsv` 自有补丁层：在 configure 完成上游 Android/GE 补丁后严格应用，产出 `patch-log-proton.txt` 并随 Actions patch-log artifact 留存
- 目标 Android bionic：x86_64 / arm64ec，SDK 28，16KB 页对齐
- 依赖 Termux 前缀库、NDK r27d、llvm-mingw 20250920、用户态 ntsync
- 同时产出 type=Proton 的 zstd `.wcp` 与 type=Wine 的 `.wcp.xz`，均面向 moonlator
- prefixPack 固定到 GameNative/bionic-prefix-files 的提交并校验 SHA256

## 在线清单

`contents.json` 提供可由远程内容清单客户端拉取的容器地址（schema 与 WinlatorWCPHub / winlator-nightly-wcp 一致），moonlator 的 Contents 列表可直接消费其 `type` / `verName` / `verCode` / `remoteUrl` 字段；WinRunner 使用本地 `.tar.xz` 导入，不读取该清单。

## 发布策略

- tag `wine-<ver>`：已真机验证的稳定版，Latest 置顶
- tag `wine-<ver>-auto`：CI 自动构建的预发布
- tag `proton-<ver>-auto-<日期>`：bionic/Proton 线预发布
- Release 正文含：上游源码 tag 与提交链接、上游更新摘要（ANNOUNCE）、本仓库补丁清单、构建与验证状态

## 本地构建

scripts/ 下各脚本可独立运行，参数见脚本头注释：

```
build.sh                 glibc 线编译（源码目录 + 安装前缀；decode 档可带 FFmpeg 前缀）
build-ffmpeg.sh          为 decode 档构建随包 FFmpeg 8.1.1 共享库
gen-prefixpack.sh        旧 glibc WHP 的前缀模板生成（历史对照）
package-winrunner.sh     WinRunner 自定义 Wine 归档打包（tar.xz）
package-whp.sh           旧 WinlatorCN WHP 组件包打包（历史对照）
build-proton.sh          bionic 线编译（GameNative/proton-wine 源目录）
package-proton.sh        moonlator 双格式打包（wcp + wcp.xz）
release-notes.sh         glibc 线 Release 正文
release-notes-proton.sh  bionic 线 Release 正文
```

## 构建原则

- 上游 tag 直编，不引入第三方二进制
- 不为通过编译降级 SDK，不注释报错代码，不删失败用例；源码编译失败直接中断构建
- `--disable-tests` 是包构建的标准配置（测试用例不编入产物），不影响编译期错误检测

## 路线图

- bionic Proton 线已支持 x86_64 + arm64ec，WCP 目标为 moonlator（WenQuanYi Micro Hei 字体替换）
- 上游 Wine 稳定版 11.23 已纳入 glibc 线构建，默认产出 WinRunner `.tar.xz`（`com.moon.win` 路径）
- glibc 线 arm64 构建（llvm-mingw PE + aarch64 unix 库）暂未立项；旧 WinlatorCN WHP 仅保留历史对照打包脚本
- 上游 tag 监听已接入 watch-upstream，自动触发预发布构建

## 许可

补丁作用于 Wine 源码，随 Wine 以 LGPL-2.1 释出；仓库脚本以 MIT 释出。
