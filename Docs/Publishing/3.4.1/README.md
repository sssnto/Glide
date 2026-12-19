# Zoet 逐影 - 私人媒体播放器 3.4.1 · 正式送审材料

**iOS / iPadOS 版本 3.4.1，构建版本 31（`APP_STORE_ELIGIBLE`）。** 审核通过后自动发布（`AFTER_APPROVAL`）。

## 此版本的新增内容（`zh-Hans`）

~~~text
全新「曜石流光」影院界面与「在看 · 片库 · 珍藏 · 随身」四栏体验，让影院海报墙与私人影像各得其所。

• 曜石流光界面与微交互：无界沉浸深黑顶栏、1px 光学微高光描边、弹簧阻尼触觉反馈与动态呼吸式进度条，横竖屏均清晰呈现片名与规格信息。
• 双模自适应播放手势：影视播放默认左滑调亮度、右滑调音量、双击播放暂停、长按画面倍速快进；家庭目录、私人频道与片段集默认上下滑动秒切上/下一条视频。
• 文件源海报墙与全源 STRM 目录树：SMB、WebDAV、本地与 STRM 目录树支持切换「影视海报墙」与「个人目录」视图，优先离线读取同目录海报与 NFO 元数据（可选配置自有 TMDB 密钥），支持局域网服务器自动发现。
• 音画增强工坊与透明规格徽章：播放页实时点亮 4K、Dolby Vision、HDR10、Atmos 与直放/转码通路标识；支持人声对白增强、深夜防震耳（DRC）、空间音频开关、五档画幅比例、色彩微调、字幕简繁无损实时转换与睡眠定时。
• 系统相册直连与私密空间：无需复制即可按时长与相簿流式刷看系统相册长视频；支持将指定媒体来源设为面容 ID 私密隐身锁与多任务切换防窥模糊。
• iCloud 跨端同步与生态联动：通过个人 Apple iCloud 键值存储自动在 iPhone 与 iPad 间同步网络来源、播放进度、收藏、私人频道、时刻与精彩片段集，支持导出 AES-GCM 口令加密全量备份包（.zoetbackup）、系统快捷指令、zoet:// 外部拉起播放及后台任务历史一键清理。
~~~

## 宣传文本（`zh-Hans`）

~~~text
既给你影院级海报墙的追剧仪式感，又懂每一段私人视频的随手刷与高光珍藏。全新曜石流光界面、双模自适应手势、音画增强工坊与 iCloud 跨设备无感同步现已就绪。
~~~

## App 审核信息中的备注（Review Notes）

~~~text
Zoet is a personal media player for iPhone and iPad. It requires no Zoet account. Users supply their own media. The app includes three original demo videos and offers no streaming catalog or paid subscription.

To review without a server or credentials:

1. Open the Library tab (片库), tap Media Sources (媒体来源) at the top-left, and select Offline Demo Library (离线演示片库), or tap Try Demo (试播演示) directly from the Watch tab (在看).
2. Tap any demo video to play. Tap the picture to toggle controls. Drag the timeline or swipe horizontally on the unzoomed picture and release to seek; press and hold the playing picture for temporary 2x speed; open Playback Settings (•••) to test Audio Enhancement (人声对白增强 / 深夜防震耳), Aspect Ratio, Sleep Timer, and Highlight Moments/Clips.
3. To test Two-Angle Playback (双视角播放), use Media Sources -> Import Video Files (导入视频文件) to import two H.264 MP4 clips from Files. In Library, tap Organize (整理), select both clips, and tap the highlighted Two-Angle (双视角) pill. Both angles share one timeline with time-offset calibration (校准) and active-audio switching.

Remote servers (Jellyfin, Emby, SMB, WebDAV), Photos library streaming, Face ID source privacy lock, iCloud key-value sync across the user's own Apple ID, and user-supplied TMDB/Assrt API keys are completely optional. Optional server-side batch rotation and cleanup require the user's own Jellyfin server with the Glide Video Toolkit plugin. No external server setup is needed to review full local playback.
~~~
