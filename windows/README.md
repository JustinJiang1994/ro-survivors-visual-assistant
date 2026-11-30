# Windows / 阿里云无影电脑版

适用于 **Windows 10/11 x64 桌面**。这是 Windows 移植预览版：窗口宿主使用 WPF + Edge WebView2，OCR 使用 Windows 繁体中文识别组件；策略引擎复用仓库中的 Swift 决策与图像检测代码。保留 macOS 版本。

## 在无影电脑上安装

1. 在 GitHub 仓库 **Actions → Windows build** 选择成功的构建，下载 `ROSurvivorsVisual-Windows-x64` artifact，解开其中的 ZIP。整个文件夹都需要保留，不能只复制 exe。
2. 安装 [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)。如果 Windows 已包含它，无需重复安装。
3. 确认繁体中文 OCR 已安装。可运行随包提供的 `Check-Environment.ps1`；缺少时由管理员在 PowerShell 执行：

   ```powershell
   Add-WindowsCapability -Online -Name Language.OCR~~~zh-TW~0.0.1.0
   ```

4. 如果启动提示缺少 VCRUNTIME/MSVCP DLL，运行包内微软官方的 `vc_redist.x64.exe`。
5. 双击 `ROSurvivorsVisual.exe`。在游戏内登录并选择角色，然后选择关卡、设置五项出征系数，点击“开始”。默认无限循环，点击“停止”释放全部按键。

登录会话仅保存在该无影电脑的 `%LOCALAPPDATA%\ROSurvivorsVisual\WebView2`，不会读取或上传 Mac 的登录资料。更换账号时先停止，再使用游戏内退出登录。助手只进入现有登录会话；密码、验证码由用户填写。

## 无影环境注意事项

- 保持无影桌面会话连接且未锁屏。断开远程会话、锁屏、最小化会保护停止。**尚未承诺断开无影客户端后继续挂机**。
- 建议桌面分辨率至少 1280×900、缩放 100%；游戏内容固定 920×617 CSS 像素。截图统一转换为 1840×1234，再做视觉识别。
- 静音调用 WebView2 原生 `IsMuted`，不会暂停游戏媒体；不要求置顶。
- 截图、OCR、决策超过 1.2 秒时不发送该帧的操作。持续出现此提示时需检查云电脑 CPU、渲染性能与 OCR 延迟，不能把过时画面用于走位。
- 画面冻结、网络/登录异常、OCR 无法确认候选等会有界恢复或停止。停止助手不等于游戏暂停。
- “运行记录”打开本地目录。每次开始建立独立 `runs/<时间>/`，保存流程、截图、OCR、决策和结算。剩余磁盘低于 2 GB 时停止，避免填满云盘；不会自动删除历史。
- 月之钟、寻宝率 300% 目标及小王/尾王拾取沿用现有策略。Windows OCR 输出与原 macOS OCR 不完全相同，**Windows 实战通关及全部战利品拾取尚未验收**。

## 开发构建

需要 Windows x64、.NET 8 SDK、Python 3.12+、Swift 6.4.3、Visual Studio 2022 C++ 构建工具和 Windows SDK。Swift 官方安装文档：<https://www.swift.org/install/windows/>。

```powershell
python -m pip install Pillow==11.3.0
./scripts/build-windows.ps1
```

产物：`dist/ROSurvivorsVisual-Windows-x64.zip`。宿主发布为 .NET 自包含包，附带 Swift DLL，不要求最终用户安装开发工具链。包未做商业代码签名。

工作流 `.github/workflows/windows.yml` 在 Windows runner 上执行截图回归、编译宿主、编译引擎，并在不包含 Swift 开发工具的 PATH 下验证打包引擎启动。构建失败不会上传成功产物。

## 代码复用与验证范围

`scripts/generate-windows-engine.py` 从 `macos/ROSurvivorsApp.swift` 提取决策方法，保持移动、选卡、选关、系数核验、剧情、头目掉落、结算循环的一份来源；只转换窗口输入和定时租约。未识别的平台依赖会直接令生成失败。`windows/Engine/ControllerIO.swift.inc` 负责本地 JSON 管道、记录和截图流程，`Raster.swift` 提供纯 Swift RGBA 缩放与裁剪。

```sh
python scripts/test-windows-core.py
```

该测试运行原分类回归及真实图像回归，并验证启动/登录点击/停止协议。Apple 特有 `CGImage.shouldInterpolate` 测试替换为 Windows 实际 RGBA 缩放后的宝箱断言。测试通过只能证明覆盖的算法与协议，不能证明无影浏览器渲染、Windows OCR 质量或实战胜率。

默认使用1840×1234原生CDP无损PNG（快速/紧凑/区域三种）。可选“原生窗口”只调整本应用显示尺寸和WebView缩放，保持920×617 CSS视口，要求实际游戏客户区1840×1234；桌面空间不足会拒绝。此模式用Windows Graphics Capture采集本窗口并裁剪游戏区，直接BGRA进入OCR/视觉，PNG证据编码与识别并行。任何尺寸不符或捕获失败均停止，禁止低分辨率上采样或静默回退。切换后先在暂停画面运行性能对比，检查原生窗口PNG与CDP PNG的布局、文字、点击坐标和耗时；原生窗口的新组合尚待无影实测。逐帧capture和timings记录实际来源、尺寸和耗时，1.2秒过期保护继续使用真实采集时间。

相关官方 API：[窗口帧捕获](https://learn.microsoft.com/windows/win32/api/windows.graphics.capture.interop/nf-windows-graphics-capture-interop-igraphicscaptureiteminterop-createforwindow)、[捕获帧时间戳](https://learn.microsoft.com/en-us/uwp/api/windows.graphics.capture.direct3d11captureframe.systemrelativetime)、[WebView2 截图](https://learn.microsoft.com/en-us/dotnet/api/microsoft.web.webview2.core.corewebview2.capturepreviewasync)、[Windows OCR](https://learn.microsoft.com/en-us/uwp/api/windows.media.ocr.ocrengine)、[窗口静音](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2_8)。
