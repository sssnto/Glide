# Glide 3.0.0 Beta 12（16）PGS 分块加载与换轨

## 播放体验

在线播放 Jellyfin 视频时，Glide 会分块接收和解析 PGS 图形字幕。当前播放位置对应的字幕已确定起止时间时，播放器可以提前显示这一句。手动从 SRT 切到 PGS 时，原字幕会保留到图形字幕可以显示。下载未完成时切走，旧请求的结果不会覆盖新选择。

字幕菜单显示等待服务器的时间。收到数据后，有总大小时显示接收百分比，否则显示已接收的数据量。诊断中的 `pgsRead` 记录轨道号、读取阶段、首批数据到达时间和已接收字节数，可用于区分服务端等待和传输延迟。

## 回归验证

2026 年 12 月 17 日，核心测试通过。PGS 单元测试覆盖跨分块数据、分片图形对象、未确定结束时间的字幕、截断数据、时间戳回绕和渲染边界。

iPhone 17 和 iPad Air 11 英寸（M4）模拟器均通过多轨字幕提前显示测试。测试片包含 8 条 PGS 和 3 条 SRT。手动从中文 SRT #13 切到中文 PGS #4 后，模拟服务器等待 5 秒再发送第一句，随后暂停 12 秒。两台模拟器均在剩余数据到达前显示了 PGS。iPhone 还验证了在传输期间切回 #13，等到原请求的预定结束时间之后，文字字幕仍然有效。

上述测试使用本地模拟服务器和合成字幕，未连接私人媒体库或真机。服务器返回首批有效数据前，播放器仍需要等待。

## 复测

运行 `GLIDE_FIXTURE_PORT=8793 GLIDE_SUBTITLE_SWITCH_FIXTURE=1 python3 Scripts/fixture_server.py`。在 GlideCompatibilityQA 的测试运行器中设置 `GLIDE_SUBTITLE_SWITCH_FIXTURE=1`，串行运行 [字幕测试](../../../UITests/GlideUITests.swift) 中的 `testJellyfinStreamingPGSShowsBeforeTransferCompletes`、`testJellyfinSwitchAwayFromStreamingPGS` 和 `testJellyfinSlowPGSUsesChineseTextThenHonorsManualPGS`。两个模拟器分开执行，避免同时消耗同一次模拟响应。
