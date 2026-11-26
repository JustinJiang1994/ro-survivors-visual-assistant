$ErrorActionPreference='Continue'
Write-Output "OS: $([Environment]::OSVersion.VersionString)"
Write-Output "64-bit Windows: $([Environment]::Is64BitOperatingSystem)"
Write-Output "Session: $env:SESSIONNAME"
Get-WindowsCapability -Online -Name 'Language.OCR*' | Select-Object Name,State
Write-Output '繁體中文 OCR 必须为 Installed: Language.OCR~~~zh-TW~0.0.1.0'
Write-Output '如缺失，请在管理员 PowerShell 中执行：'
Write-Output 'Add-WindowsCapability -Online -Name Language.OCR~~~zh-TW~0.0.1.0'
Write-Output 'WebView2 Runtime: https://developer.microsoft.com/microsoft-edge/webview2/'
Write-Output '如启动提示缺少 VCRUNTIME/MSVCP DLL，请运行压缩包内 vc_redist.x64.exe。'
Write-Output '测试时请保持无影桌面连接、未锁屏；断开会话或最小化会保护停止。'
