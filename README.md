# Zoet 逐影 · 私人媒体，自在观看

Zoet 是 iPhone 与 iPad 上的 SwiftUI 私人媒体播放器，连接本地视频、系统相册、Jellyfin、Emby、SMB、WebDAV 与 STRM 目录树，提供系统与兼容双内核播放、统一搜索、离线行程、精彩片段、方向整理与 iCloud 跨端同步。

**Zoet 3.4.1（构建 31）** 带来「曜石流光」影院界面与「在看 · 片库 · 珍藏 · 随身」四栏动线，新增双模自适应播放手势、SMB/WebDAV/本地文件源海报墙、音画增强工坊（人声对白增强、深夜防震耳、空间音频、画幅与色彩微调）、系统相册无复制直连、面容 ID 私密空间、iCloud 键值跨设备同步与后台任务历史清理。[查看 3.4.1 送审说明](Docs/Publishing/3.4.1/README.md) · [GitHub 发布页](https://github.com/sssnto/Zoet/releases/tag/3.4.1) · [3.0 更新说明](Docs/Publishing/3.0.0/zh-Hans/release-notes.txt) · [App Store](https://apps.apple.com/app/id6814679647)

拖动进度条或在未放大的画面上横滑，松手后跳到目标位置，保留原来的倍速和暂停状态。预览图取决于视频来源和解码能力。[查看预览图设置](Docs/Testing/Glide-3.0.0-Beta17/README.md)

配合 [Glide Video Toolkit 1.5.3](https://github.com/sssnto/GlideToolkit/releases/tag/v1.5.3)，Jellyfin 可以在后台清理文件，更新旋转后的目录封面并修复历史封面。遇到 `invalid_container · root.tail` 时，请升级插件并重启 Jellyfin，再[重试未完成项](Docs/Testing/Glide-3.0.0-Beta19/README.md)。**重要视频请先备份。** 插件在旋转成功并通过校验后会自动删除本次原片副本。

在线播放 Jellyfin 视频时，Zoet 可以边接收边解析 PGS 图形字幕，提前显示已确定起止时间的字幕。字幕菜单会显示等待服务器的时间、下载进度或已接收的数据量。

家庭视频按目录结构自动展示，点「播放全部」即可连续观看本层和子目录中的视频。

在家庭视频里长按一段视频，选择「双视角播放」，再点另一段，即可左右同步观看。Jellyfin 也可以在「选择」中勾选两段后点「双视角」。两边共用一个进度条，点画面上的声音标签切换收音，点「校准」调整两段录像的起始时间差。最低系统为 iOS 17。这里记录本地工程版本，实际上架状态以商店为准。

[3.0.0 Beta 14 历史目录封面修正](Docs/Testing/Glide-3.0.0-Beta14/README.md) · [3.0.0 Beta 13 后台清理与旋转副本](Docs/Testing/Glide-3.0.0-Beta13/README.md) · [3.0.0 Beta 12 PGS 分块加载与换轨](Docs/Testing/Glide-3.0.0-Beta12/README.md) · [3.0.0 Beta 11 Jellyfin 字幕选择与切换](Docs/Testing/Glide-3.0.0-Beta11/README.md) · [3.0.0 Beta 10 Jellyfin 字幕超时修复](Docs/Testing/Glide-3.0.0-Beta10/README.md) · [3.0.0 Beta 9 家庭视频目录和整层播放](Docs/Testing/Glide-3.0.0-Beta9/README.md) · [3.0.0 Beta 8 双视角同步播放](Docs/Testing/Glide-3.0.0-Beta8/README.md) · [3.0.0 Beta 7 取址超时与恢复](Docs/Testing/Glide-3.0.0-Beta7/README.md) · [3.0.0 Beta 6 Jellyfin 起播与画质切换](Docs/Testing/Glide-3.0.0-Beta6/README.md) · [3.0.0 Beta 5 首帧与进度回归](Docs/Testing/Glide-3.0.0-Beta5/README.md) · [3.0.0 Beta 4 自适应布局与界面回归](Docs/Testing/Glide-3.0.0-Beta4/README.md) · [3.0.0 Beta 3 连接恢复与内存压力测试](Docs/Testing/Glide-3.0.0-Beta3/README.md) · [3.0.0 Beta 2 观看、片库和媒体整理实测](Docs/Testing/Glide-3.0.0-Beta2/README.md) · [3.0.0 Beta 1 播放器与队列实测](Docs/Testing/Glide-3.0.0-Beta1/README.md) · [2.0.4 观看、目录和任务实测](Docs/Testing/Glide-2.0.4-Watch/README.md) · [2.0.3 重构与封面回归验证](Docs/Testing/Glide-2.0.3-Refactor/README.md) · [iPhone 首次连接](Docs/Testing/Glide-2.0.3-Refactor/phone_final.jpg) · [iPad 布局](Docs/Testing/Glide-2.0.3-Refactor/pad_final.jpg)

[官网](https://zoet.sssnto.cn/) · [支持](https://zoet.sssnto.cn/support.html) · [隐私政策](https://zoet.sssnto.cn/privacy.html) · [App Store](https://apps.apple.com/app/id6814679647)

## 家庭视频目录

片库会先显示子目录。没有子目录时直接显示视频。两者混放时，目录下方的「本层视频」只列出直接放在这里的文件。点左侧箭头返回一级，点标题跳到上级路径，点放大镜搜索，固定目录在「更多」里。

在有子目录的页面点「播放全部」，队列会包含本层和全部子目录的视频。即使搜索范围设为「仅当前层」，播放全部也会包含子目录。点搜索结果页的播放按钮则只播放匹配项。

## 拖动预览

拖动进度条可以预览目标画面。在未放大的画面上左右滑动，也能从当前时间向前或向后拖动，松手后跳转并保留播放速度。上下滑动仍可切换视频，倍速在播放控制中调整。双视角使用同一条进度，按两路的校准偏移分别显示预览。

Jellyfin 优先读取当前媒体版本的 Trickplay 缩略图。没有缩略图时，系统播放器会尝试从当前播放资源取帧。部分转码流或兼容播放来源无法提供画面时，仍会显示目标时间。

## 旋转后的文件夹预览

在 Zoet 浏览 Jellyfin 家庭视频目录时，即使原有封面标签没有变化，Zoet 也会批量检查当前可见目录的旋转记录。有可用记录时优先显示已保存方向的画面。下拉刷新可立即重新检查。已锁定的目录、手选的媒体库主图以及电影、剧集媒体库保留原来的显示方式。

- 配合插件 **1.5.0 及以上版本**，服务器启动时会检查历史旋转记录，旋转和还原成功后同步更新普通目录与上层目录。管理员可在插件设置中查看进度或手动修复。默认跳过锁定目录、媒体旁的图片和无法确认来源的内部海报。
- 在插件 **1.4.1** 上，Zoet 从当前账号的历史记录中查找已完成的主版本。优先取本层最近保存的视频，其次查找子目录。还原后的版本和已经清理原片副本的记录也有效。这个版本只提供预览。
- 兼容 **1.4.0** 等支持批量旋转的旧插件。Zoet 会在目录最近的最多 20 个视频中查找已保存方向的主版本。旧接口无法判断图片文件的来源，升级插件可使用完整历史查询。
- 查不到符合条件的视频或读取预览失败时，保留原封面。没有任何旋转记录的文件无法仅靠图片比例判断朝向。

## 清理隐藏视频

进入 **任务 → 空间清理**，选定来源，按视频勾选或分组全选，核对文件数量和预计大小后再确认永久删除。设置的「下载与存储」、文件整理和旋转任务也有入口。清理与离线下载、海报缓存相互独立。

- Jellyfin 12.2 的后台清理需要 Glide 视频工具 1.4.0 或更高版本。升级插件并重启 Jellyfin。旧插件提供的清单仅供查看。
- 仅管理员可清理允许目录内所有用户的已完成任务。一次可提交最多 10,000 项。服务器确认接收后可以退出 Zoet，重新进入同一来源的「空间清理」查看进度和结果。停止后续清理时，已经开始删除的这组文件会先处理完。已删除内容无法还原。
- 新版 Zoet 提交的单个和批量旋转会在服务器完成替换并校验后，自动删除该次旋转的原片副本。当前视频保留。历史备份、旧客户端提交的任务和还原操作不会触发自动清理。失败或结果不确定时保留副本供核对。
- 删除视频仍先移入回收目录。确认永久清理时，会一并清理当时移入回收目录的字幕。
- WebDAV 只查找当前设备为此来源记录并已确认的旋转备份。旧版记录可能需要临时下载备份校验。未知文件、未确认任务和无法验证的备份会保留。
- 不会自动清空任何目录。实际释放容量取决于 NAS 快照、文件系统和服务器回收策略。建议先播放检查当前视频，再清理旧备份。

## 当前工作区

- **观看**显示续播位置、剩余时长和接下来的视频。可直接选播队列中的任意一项，长按主卡可从头播放。支持查看最近目录和离线播放，保留按时间选片、私人频道和链接播放。
- **最近目录**在本机保存最近成功打开的 6 个子目录。长按可从列表移除。文件来源关闭播放记录时仅保留该来源的上次位置，删除来源会移除对应的最近目录。
- **iPad** 在宽度足够时显示片库来源侧栏，服务器任务可并排查看详情。窄窗口和辅助大字号使用单栏。
- **片库**支持网格与列表切换。文件切换来源后就能看到读取状态，电影和剧集保留作品详情及原位勾选。
- **收藏**保留视频、历史、片段集、时刻与离线入口。**任务**可直接点按进行中或需处理的计数筛选，单个来源更新失败时可单独重试。
- **播放器**会根据可用宽度排列控件，跳转秒数跟随设置。系统外观、深色模式和辅助字号继续可用。

## 2.0 历史设计与验收

- **观看**：继续观看优先，集中按时间选片、私人频道和媒体来源。
- **片库**：缩减重复标题和工具区，突出作品名、季集、片长与来源；辅助字号采用左图右文。
- **收藏**：收藏视频先出现，可切换观看历史，保留时刻与精彩片段集。
- **任务**：下载与 Jellyfin 旋转队列集中查看，按进行中、需处理和全部筛选。
- **原位整理**：在原视频网格直接勾选，保留当前方向预览；保存后更新缩略图与方向状态。
- 沿用系统蓝与自动明暗，保留音轨、字幕、倍速、双指缩放及系统／兼容播放路线。

[完整设计规范](Docs/Design/Glide-2.0/Design-Spec.md) · [候选说明](Docs/Design/Glide-2.0/Release-Notes.md) · [实际界面与验收](Docs/Testing/Glide-2.0/README.md) · [2.0 发布材料](Docs/Publishing/2.0.0/README.md)

## 主要能力

| 场景 | 能力 |
| --- | --- |
| 媒体来源 | 本地导入／授权目录、Jellyfin、Emby、SMB 2/3、WebDAV、HTTP(S) 与 STRM |
| 找片与编排 | 跨来源搜索、来源／版本选择、按时长选片、私人频道与剧集顺序 |
| 离线观看 | 下载队列、按时间和容量准备行程、出发前检查、离线播放与续播 |
| 片段回看 | 内容地图、章节、时刻、起止片段、跨视频合集与独立进度 |
| 播放控制 | 系统与 VLC 兼容内核、轨道切换、倍速、缩放、文字字幕定位与循环 |
| 字幕 | 外挂与双字幕、原样 ASS／SSA 字体颜色及特效、具备提取条件的 Jellyfin PGS |
| 方向整理 | 播放器内预览；可写 WebDAV 保存／还原；Jellyfin 插件服务器处理、原位多选与串行队列 |

方向保存覆盖符合条件的 MP4／MOV／M4V。WebDAV 需要下载、设备处理及回传；Jellyfin 配套插件在用户自己的服务器处理。插件当前 **Glide Toolkit 1.1.1** 面向 Jellyfin 12.2 的 Linux／NAS Docker 环境，需要匹配版本、用户授权和可写媒体目录。SMB 与 Emby 暂不提供相同原文件方向保存。

[方向整理说明](Docs/Glide-1.16.0-Video-Rotation.md) · [Jellyfin 服务器处理](Docs/Glide-1.16.0-Jellyfin-Server-Rotation.md) · [批量队列](Docs/Glide-1.16.0-Batch-Rotation.md) · [插件安装与打包](https://github.com/sssnto/GlideToolkit)

## 开发与验证

- iOS 17 或更高版本；本轮使用 Xcode 27.1，iPhone 17／iOS 26.3.1 模拟器验收。
- 首次运行 `python3 Scripts/prepare_compatibility_sdk.py` 准备固定 MobileVLCKit SDK，然后打开现有 `Zoet.xcodeproj`，选择 `Zoet` scheme。无需 `pod install`；真机运行时选择自己的开发团队。独立验证可用 `ZoetCompatibilityQA` scheme。
- 准备脚本保留并校验 MobileVLCKit 的 dSYM UUID、规范公开头文件引用；生成的 SDK、构建缓存、签名和归档不上传到仓库。分发时可运行 `python3 Scripts/release_preflight.py --archive "/绝对路径/Zoet.xcarchive"` 检查实际归档。
- `swift test -j 1` 运行核心规则回归；`python3 Scripts/release_preflight.py` 执行静态发布预检。
- 当前工作区的测试范围见[重构验收](Docs/Design/Workspace-Refresh/README.md)。2.0 的早期验证留在原目录，实体设备、真实来源、升级和分发归档仍需单独验收。

2.0 不改变现有来源、收藏、进度、离线和服务器备份格式。用户已完成 1.16 阶段真机方向保存及原网格勾选测试；2.0 的主要新增验收是信息架构与界面路径，不能替代完整的真实媒体矩阵。

## 网站与发布

`Website/` 是可审阅的官网源文件。实际 GitHub Pages 部署使用既有仓库 `sssnto/zoet-privacy` 的 `main` 根目录及域名 `zoet.sssnto.cn`。

- `python3 Scripts/check_website.py`：文档语义、本地资源、锚点与域名检查。
- `python3 Scripts/sync_website.py --checkout <Pages检出目录>`：同步经过检查的网站，不自动提交或推送。
- `python3 Scripts/verify_website_deployment.py --output <结果文件>`：比对公开 URL 字节与源文件。

官网的“即将发布”与“商店已发布”分开标示，应用实际上架后再更新公开版本状态。发布字段、审核路径与更新公告见 [2.0 发布材料](Docs/Publishing/2.0.0/README.md)。

Zoet 不提供影视片源或在线字幕搜索。请仅连接并处理有权访问的内容。

## 独立 Jellyfin 插件

插件源码、版本和安装包在 [sssnto/GlideToolkit](https://github.com/sssnto/GlideToolkit) 独立维护。Jellyfin 管理员可在“插件 → 存储库”添加：

```text
https://raw.githubusercontent.com/sssnto/GlideToolkit/main/manifest.json
```

随后在插件目录安装 Glide Video Toolkit 并重启 Jellyfin。已有手动安装的 1.1.0 首次迁移请主动选择 1.1.1.0 安装，保留配置、任务记录及备份；之后可使用 Jellyfin 的插件更新机制。详见独立仓库安装指南。

客户端通过 `Server` 子模块固定配套源码。需要构建插件或运行服务端回归时，先执行 `git submodule update --init Server`；仅构建 iOS 应用不依赖此子模块。
