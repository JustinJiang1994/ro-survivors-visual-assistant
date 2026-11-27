# 捕获诊断宿主更新

此包只用于已完整解压的 Windows x64 版本 `261e9d660a91beec1f72dc2a465b669391d3a3f0`，不是独立安装包。Swift 引擎、.NET 与 WebView2 依赖均未更改。

1. 停止并关闭助手。
2. 在原程序目录新建备份文件夹，将原 `ROSurvivorsVisual.exe`、`ROSurvivorsVisual.dll`、`ROSurvivorsVisual.pdb`、`build-version.txt` 复制到备份文件夹。
3. 将本包同名四个文件复制到原程序目录，替换旧文件；不要删除原目录内其他文件。
4. 核对新的 `build-version.txt` 后运行。出现问题时关闭助手，再从备份恢复四个文件。

本次在观察到完整、对齐的五行系数名称且缺少百分比时，以实际识别出的同列百分比为锚点，放大数字列补充 OCR。只接受带百分号、合法范围及步长、行位置匹配的结果；不会猜测缺失数值。没有放宽帧龄或出发前五项核对保护。请保留 `runs` 中的原始识别帧、`flow.json` 和 `decisions.jsonl`。
