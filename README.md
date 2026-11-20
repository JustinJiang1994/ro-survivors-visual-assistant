# RO Survivors Visual Assistant

面向 macOS 的独立视觉游戏助手。使用 Swift、WKWebView 和 Apple Vision OCR，通过截图识别与本应用内的键鼠事件完成操作。

**开发预览版：基础单局链路已有实测，尚未通关，尚未实现怪物识别与避险。**

## 功能与边界

- 固定 920 × 650 点窗口，独立保存 WebKit 登录会话。
- 识别大厅、远征、战斗、选卡、暂停与结算。
- 从大厅自动进入普隆德拉原野，基础方形巡航，按策略选择部分魔法师技能。
- 从屏幕文字读取坐标，处理坐标拆段与括号漏识别。
- 结算文字保存至 `dist/visual-samples/run-*.json`，单局后停止。
- 输入只发送到本应用的 WKWebView，使用画面识别和本地键鼠事件完成交互。
- 不依赖系统辅助使用授权；窗口需保持显示。后台与遮挡情况下的稳定性仍需继续验证。

## 构建与运行

需要 macOS、Xcode Command Line Tools。

```sh
bash scripts/build-macos.sh
open dist/ROSurvivorsVisual.app
```

登录并进入已有角色大厅后，点击“刷原野 1 局”。构建使用临时签名，未完成正式签名、公证与发行验收。

## 测试

```sh
bash scripts/test-macos.sh
```

目前有 10 项场景、选卡与坐标解析检查。已有实战验证自动进场、移动、选卡与死亡结算保存；最近记录为 0:42、16 击杀、580 伤害。最后一次坐标容错修复尚待新版实战回归。死亡结算不等于通关。

完整验收目标见 [GOAL.md](GOAL.md)。

## 项目声明

由 JustinJiang1994 维护的独立 macOS 视觉助手。项目非 RO Survivors 官方作品；游戏商标、画面、音乐和内容属于各自权利人，仓库不分发游戏素材。
