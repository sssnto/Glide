# Glide 3.0.0 Beta 11（15）Jellyfin 字幕选择与切换

## 字幕选择

详情页的「自动」显示可选轨道数。进入播放时，从详情页手动选择的字幕优先于上次保存的关闭状态或其他轨道。

自动选择的 PGS 图形字幕读取失败或超过 5 秒未就绪时，Glide 会尝试同语言的文字字幕，采用最先加载成功的轨道。开启「仅强制字幕」时，备选字幕也必须是强制轨道。手动选定的轨道不会被自动替换。

手动切换时，原字幕持续显示到新轨道就绪。字幕菜单显示语言、格式和轨道号，并区分「读取中」「重试」和「关闭字幕」。在线提取 Jellyfin 内嵌字幕的请求超时延长至 90 秒，单次资源请求上限为 120 秒。视频请求的超时设置保持不变。

## 回归验证

2026 年 12 月 17 日，核心测试通过。iPhone 17 模拟器验证了从详情页覆盖已保存的关闭状态、慢字幕延后显示、超时后重试、读取过程中关闭和切换轨道，以及 SRT、PGS、ASS 连续切换。

iPhone 17 与 iPad Air 11 英寸（M4）模拟器均通过连续切换测试。默认中文 PGS 响应延迟时，先显示同语言的 SRT。随后手动选择 PGS，模拟服务器延迟 31 秒返回，等待时保留 SRT，收到图形字幕后替换。最后切换到 ASS，检查视频画布渲染出的字幕图层。验证使用本地测试服务器，未连接真实 Jellyfin 服务器或真机。

## 复测

运行 `GLIDE_FIXTURE_PORT=8793 GLIDE_SUBTITLE_SWITCH_FIXTURE=1 python3 Scripts/fixture_server.py`。在 GlideCompatibilityQA 的测试运行器中设置 `GLIDE_SUBTITLE_SWITCH_FIXTURE=1`，串行运行 [Jellyfin 字幕测试](../../../UITests/GlideUITests.swift) 中的 `testJellyfinSlowPGSUsesChineseTextThenHonorsManualPGS` 和 `testJellyfinDetailSubtitleOverridesRememberedOff` 等用例。
