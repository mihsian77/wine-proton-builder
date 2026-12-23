# wine-proton-builder

面向 Winlator 系 Android 容器应用的 Wine 自动构建仓库。从上游 tag 出发编译，产出可直接导入的容器包，Release 正文记录上游来源、更新摘要与补丁清单。

## 产物

| 资产 | 格式 | 适用 |
|---|---|---|
| `wine-<版本>-x86_64.whp` | WHIP 容器包 | winlator-pulse |
| `wine-<版本>-x86_64.wcp` | WCP 容器包 | ludashi_plus |
| `proton-<版本>-<架构>.wcp` | WCP（zstd） | GameNative（type=Proton） |
| `proton-wine-<版本>-<架构>.wcp.xz` | WCP（xz） | CMOD / Ludashi（type=Wine） |

包内构成：

- PE 侧 i386 + x86_64（WOW64 模式），NLS 中文资源随 PE 编入
- unix 库按 16KB 页对齐，适配 16KB 页设备
- prefix 由包内 wine 自身执行 wineboot 生成，注册表版本与产物一致，并注入 Noto CJK 中文字体
- 每个 Release 附 SHA256SUMS.txt 与 patch-log.txt

## 补丁

- `patches/winlator-glibc-paths.patch`：路径修正。glibc 环境下 wineserver socket 目录与 NLS 路径指向容器 rootfs，z 盘映射 rootfs。
- `patches/enhanced/`：增强补丁集，逐件独立、可按需取舍（dnsapi 走 libresolv、midimap 音频映射、win32u 剪贴板等），详见 docs/patches.md。

## 构建

两条线，各自独立工作流。

**glibc 线**（Wine 基线直编，`sources.tsv` 有映射时走指定树与提交）：GitHub Actions → Build Wine

| 输入 | 说明 |
|---|---|
| versions | Wine 版本号，逗号分隔可多版本并行构建（如 `10.10,10.15`）；未映射版本走上游 tag `wine-<ver>` |
| profile | core：仅路径修正；enhanced：路径修正 + 增强补丁集 |
| publish | 构建成功后发布 Release |
| prerelease | 预发布标记（自动构建、未经真机验证时使用） |

多版本会按 `versions` 列表生成矩阵，每个版本在独立 runner 上并行构建。Build Wine 使用 ccache 缓存编译结果（按版本、profile 和补丁/构建脚本哈希区分），重复构建同一组合时跳过未变化的编译单元；编译线程数取 runner 的 `nproc`。

**bionic 线**（GameNative/proton-wine 基底）：GitHub Actions → Build Proton
- 目标 Android bionic：x86_64 / arm64ec，SDK 28，16KB 页对齐
- 依赖 Termux 前缀库、NDK r27d、llvm-mingw 20250920、用户态 ntsync
- 同时产出 GameNative 用 zstd `.wcp` 与 CMOD/Ludashi 用 `.wcp.xz`

## 在线清单

`contents.json` 提供全部容器的在线拉取地址（schema 与 WinlatorWCPHub / winlator-nightly-wcp 一致）。注意：WinlatorCN 11.2 不解析远程清单，wine 包仅支持本地导入；CMOD 系 app 才消费此清单。

## 发布策略

- tag `wine-<ver>`：已真机验证的稳定版，Latest 置顶
- tag `wine-<ver>-auto`：CI 自动构建的预发布
- tag `proton-<ver>-auto`：bionic/Proton 线预发布；同日多次构建再追加构建号或日期区分。历史两线后缀格式不一，不追溯改动，后续新 Release 统一按 `<线>-<版本>-auto` 起头
- Release 正文含：上游源码 tag 与提交链接、上游更新摘要（ANNOUNCE）、本仓库补丁清单、构建与验证状态

## 本地构建

scripts/ 下各脚本可独立运行，参数见脚本头注释：

```
build.sh             glibc 线编译（源码目录 + 安装前缀）
gen-prefixpack.sh    用包内 wine 生成 prefixPack
package-whp.sh       打 WHIP 包
package-wcp.sh       打 WCP 包
build-proton.sh      bionic 线编译（GameNative/proton-wine 源目录）
package-proton.sh    bionic 线双格式打包（wcp + wcp.xz）
release-notes.sh     glibc 线 Release 正文
release-notes-proton.sh  bionic 线 Release 正文
```

## 构建原则

- 上游 tag 直编，不引入第三方二进制
- 不为通过编译降级 SDK，不注释报错代码，不删失败用例；源码编译失败直接中断构建
- `--disable-tests` 是包构建的标准配置（测试用例不编入产物），不影响编译期错误检测

## 路线图

- bionic Proton 线已接入，arm64ec 架构待首个构建验证
- glibc 线 arm64 构建（llvm-mingw PE + aarch64 unix 库）
- 上游 tag 监听已接入 watch-upstream，自动触发预发布构建

## 许可

补丁作用于 Wine 源码，随 Wine 以 LGPL-2.1 释出；仓库脚本以 MIT 释出。
