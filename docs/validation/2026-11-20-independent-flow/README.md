# 独立链路验证

1087c0391c2435af47f54d4a015fc7d62056b256：启动应用后仅点击一次“刷原野2局”，其后没有人工点击、移动或Raise。完整日志flow-1795167655820证明账号保留登录态进入、角色开始游戏、单人大厅、队长交谈、选原野、出发、战斗选卡、结算返回角色及下一局回圈均由代码执行。登录态失效后的账号密码认证未测试、未声称支持。

首局3:29死亡，Lv9、281击杀、1头目、43k（冰箭27k、属性附加11k、火箭3.2k、雷击1.6k）。第二局5:25死亡，Lv13、626击杀、1头目、104k（冰箭45k、属性附加19k、心灵爆破16k、火箭14k、火墙10k）。两局均自动保存返回大厅，但无胜利，因此尚未满足最新验收。

第二局4:46出现后台停更，代码反复恢复普通窗口并最终继续到结算，未人工干预。恢复日志active=false、visible=false，窗口仍被遮挡；恢复耗时较长。下一轮试用WKPreferences.inactiveSchedulingPolicy=.none，仅自动运行期间启用，停止恢复.suspend；这是公开WebKit后台任务策略，不读取游戏状态。效果需实测。

参考：[Apple后台调度](https://developer.apple.com/documentation/webkit/wkpreferences/inactiveschedulingpolicy-swift.property)、[普通层级前置](https://developer.apple.com/documentation/appkit/nswindow/orderfrontregardless())。不把该API文档当作本游戏渲染稳定性的证明。
