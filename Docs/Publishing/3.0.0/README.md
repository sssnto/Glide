# Glide 视频播放器 3.0.0 · 送审材料

**iOS 版本 3.0.0，构建版本 23。** 在 [App Store Connect](https://appstoreconnect.apple.com/apps/6814679647/distribution) 核对应用名称和版本。若已有 3.0.0 草稿，直接编辑即可。构建区请选择 3.0.0（23）。

## 此版本的新增内容

~~~text
Glide 3.0 支持同时看两个视角。把两台相机拍下的同一刻放在一起，找到想看的细节。

• 双视角播放。在家庭视频里长按一段录像，选择「双视角播放」，再点另一段。左右画面共用一条进度条，能校准开拍时间差，也能切换收音。
• 拖动预览。拖动进度条或在画面上左右滑动，松手就能跳转。支持预览的片源会显示目标画面，跳转后保留原来的倍速和暂停状态。
• 家庭视频按目录浏览。在上层点「播放全部」，就能连着看完当前目录和子目录里的视频。
• 重新布局片库和播放器。海报列数随窗口宽度调整，减少顶部留白。播放时可以先看队列，再选下一段。
• 改进 Jellyfin 起播和字幕切换。等待服务器字幕时可先看视频，PGS 图形字幕支持边下载边解析。
• 配合新版 Jellyfin 插件，可在后台清理文件，更新旋转后的文件夹封面，并修复历史封面。

重要视频请先备份。新版 Jellyfin 插件会在旋转成功并通过校验后删除本次生成的原片副本。
~~~

## 宣传文本

~~~text
同一场演出，两台相机，一条进度条。用 Glide 3.0 左右同步回看两个视角，校准开拍时间差，随时切换收音。拖动进度条预览画面，快速找到想重看的那一刻。
~~~

## App 审核信息中的备注

~~~text
Glide is a personal media player for iPhone and iPad. It requires no Glide account. Users supply their own media. The app includes three original demo videos and offers no streaming catalog or subscription.

To review without a server or credentials

1. Open Library (片库), open Media Sources (媒体来源, drive icon) and select Offline Demo Library (离线演示片库).
2. Tap a demo video. Tap the picture to show controls. Drag the timeline or swipe horizontally on the unzoomed picture and release to seek. The speed and pause state are preserved. Frame previews depend on the source.
3. To try the two-angle player, use Media Sources to import two compatible H.264 MP4 clips from Files. In the local video list, long-press one clip, choose 双视角播放 and select the second. Both sides share one timeline. Use 校准 to align different start times, or tap the audio indicator to change the audible side.

Remote sources are optional and use the user's own server. Server subtitle options depend on available tracks. Optional server-side file rotation, folder artwork repair and cleanup require a compatible Glide Video Toolkit plugin and write access on the user's Jellyfin server. No server setup or file modification is needed to review local playback.
~~~

## 其他字段

- 如果描述中还保留旧版本号，可粘贴[新版描述](zh-Hans/description.txt)。
- 应用名称、副标题和关键词可沿用现有设置。[简体中文文案](zh-Hans/)和[结构化资料](metadata-zh-Hans.json)提供参考。
- [技术支持](https://glide.sssnto.cn/support.html) 和 [隐私政策](https://glide.sssnto.cn/privacy.html)。
- 检查截图、审核联系人、隐私信息和出口合规信息。若希望审核通过后直接上线，请选择「自动发布此版本」。
- 保存后点「添加以供审核」，在提交页确认版本与待审项目，再点「提交以供审核」。可在 App 审核页面核实状态。

[Apple 版本更新说明](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/) · [Apple 提交审核说明](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)

## 构建核对

正式归档来自 [ef7a032](https://github.com/sssnto/Glide/commit/ef7a03292898b206d98008c6cc24b17a5f3b6a2b)。归档签名、版本和调试符号已核对，构建 23 的 Apple 处理状态为 `VALID`。App Store 审核和发布状态以 App Store Connect 为准。
