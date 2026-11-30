# 无影显示设备复核（2026-11-30，上海）

总目标未完成。72e0ae9 新候选运行确认未收到；本轮未覆盖或启动该版本，未改变云电脑规格、驱动和防护设置。上一轮取得部署、运行与性能证据，属于实际进展。

## 实际观察

10:34–10:35 通过 CUA 重新取得无影查看器的当前桌面，桌面无助手窗口，任务栏也无助手运行标记。不能仅凭桌面推断后台进程已退出；未重启助手。此前窗口均不再可见，不能沿用昨日运行中的场景。

当前 dxdiag：Windows Server 2022 Datacenter 64位，内部版本20348；Xeon Platinum，8 CPU，约2.5GHz；16384MB RAM。显示页为 `AspDod controller`，制造商alibaba，芯片Wuying，设备类型“仅显示设备”；专用显存0MB，共享7927MB，驱动aspdod.sys 18.4.50.343，WDDM1.3。

随后从 Windows 开始按钮右键菜单打开设备管理器，展开“显示适配器”，当前列出：

- AspDod controller
- Aspldd controller

当前可见设备列表中没有 NVIDIA GPU、未知显示设备或带黄色警告的显示设备。桌面的 GeForce Experience 快捷方式不能证明当前分配了 NVIDIA 硬件。截图为本轮 CUA 工具输出，未另存为本地附件。

## 官方资料交叉核验

查阅日期2026-11-30。阿里云[个人版客户端常见问题](https://help.aliyun.com/zh/edsp/support/faqs-about-clients)明确经济、流畅、性能模式不带GPU，电竞模式配备GPU。另见[个人版快速入门](https://help.aliyun.com/zh/edsp/getting-started/standard-edition-getting-started-details)。

因此，当前硬件列表与流畅模式无GPU相符；不能把当前现象简单解释为需要重装NVIDIA驱动。只增加CPU/内存的性能模式不会获得GPU。以上并不证明 RO 助手必须依赖电竞模式，更没有证明换GPU后各项验收会通过；仍需原生截图性能对比及同场景运行证据。

## 代码检查与下一步

当前仓库主分支ac66636，检查时工作区干净。大厅导航仅接受已见的队长文字及明确别名，缺失目标时不编造坐标；Windows当前使用上下分区OCR与独立顶部OCR，原始大厅漏读仍需 Windows 当前图上的识别证据。未凭旧macOS图片盲加别名或降低置信要求。

72e0ae9已完成构建、发布、无影解压与完整版本核对。等待用户确认该未签名构建的更新运行后，先做三种无损截图对比，再根据实际结果决定采集优化和运行环境调整，不能把再次启动当成修复证据。
