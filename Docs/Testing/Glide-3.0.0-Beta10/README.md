# Glide 3.0.0 Beta 10（14）Jellyfin 字幕超时修复

## 播放与重试

Glide 先协商视频流，再并行启动播放器和字幕请求。本机支持的文本、ASS、SSA 和 PGS 字幕加载完成后跟随当前播放位置显示。需要服务器烧录到画面中的字幕仍由服务器处理。

字幕请求失败时，视频继续播放。打开「字幕」菜单，点标有「读取失败，点此重试」的轨道即可重新加载，也可以直接选择其他轨道。切集、关闭字幕或切换轨道后，旧请求的结果会被丢弃。

## 回归验证

2026 年 12 月 17 日，369 项 Swift Testing 和 12 项 XCTest 核心测试通过。iPhone 17 模拟器完成 6 项 Jellyfin 播放测试，覆盖慢字幕自动显示、超时后重试、等待时关闭或换轨、重新启用字幕，以及 PGS 图形字幕与音轨切换。

在 iPhone 17 和 iPad Air 11 英寸（M4）模拟器上，测试服务器将默认字幕的首次响应延迟 32 秒，保持视频分片正常返回。两台模拟器均在字幕返回前显示画面，播放进度超过 27 秒，随后可从菜单重试同一轨道并显示字幕。测试使用本地样例，未连接真实 Jellyfin 服务器或真机。

## 复测方法

运行 `GLIDE_FIXTURE_PORT=8793 GLIDE_SUBTITLE_SWITCH_FIXTURE=1 python3 Scripts/fixture_server.py`。在 GlideCompatibilityQA 测试运行器中设置 `GLIDE_SUBTITLE_SWITCH_FIXTURE=1`，串行运行 [Jellyfin 字幕测试](../../../UITests/GlideUITests.swift) 中的 `testJellyfinSubtitleTimeoutKeepsPlayingAndAllowsRetry` 等用例。
