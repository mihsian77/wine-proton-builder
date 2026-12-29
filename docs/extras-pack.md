# 可选运行库包（wine-runtime-extras）

给 Wine 前缀补 .NET / 内嵌网页 / VC++ / DirectX 9 运行时的**可选扩展包**。它不进入 Wine/Proton 运行时包，也不改变 Wine 本体；不装运行库的容器不受影响。

由 `scripts/make-extras-pack.sh` 生成：

```bash
scripts/make-extras-pack.sh --cache /path/to/cache --out /path/to/out
```

脚本固定组件版本与 SHA-256，只从官方地址下载；默认输出 `dist/extras/wine-runtime-extras.zip`（`dist/` 不入库）。

## 包内组件

| 组件 | 版本 | 用途 |
|---|---|---|
| Wine Mono | 10.1.0（x86） | Wine 10.10 源码树 `WINE_MONO_VERSION` 对应版本，.NET 应用 |
| Wine Mono | 11.3.0（x86） | Wine 11.23 源码树 `WINE_MONO_VERSION` 对应版本，.NET 应用 |
| Wine Gecko | 2.47.4（x86 + x86_64） | 两版源码树 `GECKO_VERSION` 对应版本，内嵌浏览器/IE 依赖 |
| Visual C++ 2015–2022 Redistributable | x86 / x64 | MSVC 运行库；官方 aka.ms 当前版本 |
| DirectX 9.0c End-User Runtime | June 2010 redist | 老游戏 D3DX9/D3DCompiler 等运行库 |

## 使用

解压后进入 `wine-runtime-extras` 目录，在 Wine 命令窗口执行：

```bat
install.cmd 10    :: Wine 10.10 线，安装 Mono 10.1.0
install.cmd 11    :: Wine 11.23 线，安装 Mono 11.3.0
```

`install.cmd` 依次静默安装 Mono、Gecko（x86 + x86_64）、VC++（x86 + x64）、DirectX 9；也可以单独运行包内对应 MSI/EXE。安装完成后重启容器或执行 `wineboot -u`。具体文件与校验值见包内 `README.txt`、`SHA256SUMS.txt`。

## 不包含

- .NET Framework 3.5 / 4.8、VC++ 2005–2013：体积大、按游戏安装，不塞默认包。
- Windows 11 版本伪装、.NET 8/9、来源不明的系统 DLL 替换。
- Tahoma Bold 字模（许可未清，默认关闭）。

## 本地验证范围

- 生成脚本：组件 SHA-256 逐一核对，ZIP 完整性 `unzip -tq` 通过，包内 `SHA256SUMS.txt` 逐一校验通过。
- Wine 11.23 临时前缀 Xvfb：`wine-mono-11.3.0-x86.msi` 静默安装成功并落盘到 `drive_c/windows/mono`；`wine-gecko-2.47.4-x86_64.msi` 安装成功；`VC_redist.x64.exe` 安装后 `system32` 出现 `vcruntime140*.dll`/`msvcp140.dll`；`directx_Jun2010_redist.exe /Q /T:` 可解出 DirectX 安装文件。
- 未验证：真机 moonlator / WinRunner 容器内安装、DirectX `DXSETUP.exe /silent` 完整安装、x86 组件在 32 位前缀内的运行、Mono/Gecko 在真实应用中的加载。均需真机/人工复核。