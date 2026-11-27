# 引擎与宿主小更新

此包只用于已完整解压的 Windows x64 版本 `261e9d660a91beec1f72dc2a465b669391d3a3f0`（包括随后已应用 dca26eb 宿主更新的目录），不是独立安装包。.NET、WebView2 和 Swift 运行库未更改；本包包含新 Swift 引擎，必须一起替换。

1. 停止并关闭助手。
2. 备份原 `ROSurvivorsVisual.exe`、`ROSurvivorsVisual.dll`、`ROSurvivorsVisual.pdb`、`build-version.txt` 和 `engine/ro-engine.exe`。
3. 将本包内容复制到原程序目录，替换上述文件，并合并 `engine` 子目录；不要删除其他运行库。
4. 核对新的 `build-version.txt` 后运行。出现问题时关闭助手，再恢复上述五个文件。

本次修复 Windows OCR 带空格的战斗计时器及血量斜线误读为 V；战斗补充判断同时要求固定位置的计时器、EXP 和世界坐标，暂停及选卡仍优先。保留 dca26eb 的五项系数补充识别与帧龄保护。请保留 `runs` 中原始识别帧、`flow.json` 和 `decisions.jsonl`。
