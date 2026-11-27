# 捕获诊断宿主更新

此包只用于已完整解压的 Windows x64 版本 `46a6ee24945b909f7ef9fac131c4be3f5d926701`，不是独立安装包。Swift 引擎、.NET 与 WebView2 依赖均未更改。

1. 停止并关闭助手。
2. 在原程序目录新建备份文件夹，将原 `ROSurvivorsVisual.exe`、`ROSurvivorsVisual.dll`、`ROSurvivorsVisual.pdb`、`build-version.txt` 复制到备份文件夹。
3. 将本包同名四个文件复制到原程序目录，替换旧文件；不要删除原目录内其他文件。
4. 核对新的 `build-version.txt` 后运行。出现问题时关闭助手，再从备份恢复四个文件。

本次仅细化窗口帧时间戳错误和尺寸错误的诊断，并将 QPC 采样放在读取帧时间之后。没有放宽帧龄保护，也未宣称修复无影上的捕获性能问题。请保留 `runs` 中的 `last-stale.json` 和 `decisions.jsonl` 供定位。
