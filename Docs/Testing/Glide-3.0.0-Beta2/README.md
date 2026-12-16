# Glide 3.0.0 Beta 2（6）

2026 年 12 月 16 日。基于 [Beta 1（5）](../Glide-3.0.0-Beta1/README.md) 的播放器与队列，更新观看页、片库和 Jellyfin 批量整理。最低部署版本为 iOS 17，沿用已有片库、收藏、进度、离线文件和插件协议。

## 从观看页选片

| 继续观看 | 向左滑动预览 | 深色外观 |
| --- | --- | --- |
| ![继续观看](Watch.png) | ![预览第二部](Preview.png) | ![深色观看页](Dark.png) |

- 上方封面可左右滑动，也可以点下方缩略图。预览不会启动播放器或改写进度。点大封面播放当前预览，长按可从头播放。
- [观看队列](../../../Glide/Core/WatchWorkspace.swift) 把首页预览限定在当前项和后续最多四项。点「播放队列」可查看所有已加载项目，尚未载入的目录内容在播放后补充。选择第二项后播放，上一项仍然可用。目录和剧集保留各自的顺序，独立影片不会自动接入其他历史记录。
- [观看页](../../../Glide/Views/DiscoveryHomeView.swift) 负责进入播放和切换来源，[封面与缩略图](../../../Glide/Views/WatchSpotlight.swift) 负责当前预览。进入播放器后继续使用 Beta 1 的队列和手势。

## 片库与路径

| 片库 | 只看收藏 | 列表 |
| --- | --- | --- |
| ![片库](Library.png) | ![收藏筛选](Favorites.png) | ![列表](Rows.png) |

- 「未看完」沿用播放器的续播判断，优先使用当前设备记录的进度。搜索词和所选分类同时生效。「播放搜索结果」只使用对应的结果集。更改范围会取消旧的播放准备任务。
- 已完整读取的文件目录直接使用本次扫描结果。切换目录、调整浏览范围或扫描中断时不会套用其他目录的结果。[目录路径](../../../Glide/Views/LibraryNavigation.swift) 共用同一套返回和固定操作，点路径中的任意上级可以跨层跳转。
- 搜索框和分类随内容滚动，返回、路径及媒体与目录切换保留在上方。[大字号](Accessibility.png)时自动使用单列列表。

## Jellyfin 批量整理

| 目录跳转 | 选择视频 | 复核清单 |
| --- | --- | --- |
| ![目录路径](Breadcrumb.png) | ![选择](Selection.png) | ![已选清单](Review.png) |

1. 在片库点「选择」，逐个勾选视频或全选已加载的项目。点「已选」可复核顺序，移出单项或清空。清单会显示被搜索或分类隐藏的项目。
2. 取消移动、取消删除或关闭确认页都会保留选择。提交成功后才自动退出选择模式。退出当前目录或主动取消选择会清空清单。
3. [选择模型](../../../Glide/Core/MediaBatchSelection.swift) 按加入顺序去重。每批旋转最多 1,000 个，移动和删除最多 500 个家庭视频。全选超限时保持原选择。所有文件大小都已知且能安全相加时才显示合计。
4. 文件检查结果必须和所选编号逐一匹配。重复、缺失或错误的编号都会阻止提交。改变旋转方向、已选项目或移动目标会更新对应的请求编号。

## 验收记录

- [观看和筛选测试](../../../Tests/WatchWorkspaceTests.swift) 及 [整理测试](../../../Tests/MediaBatchSelectionTests.swift) 覆盖队列边界、进度覆盖、跨页去重、批次上限、大小溢出和服务器文件核对。
- 启用本机 WebDAV 测试服务。Debug 通过 340 个 Swift Testing 用例及 12 个 XCTest 用例。Release 通过 339 个 Swift Testing 用例及 12 个 XCTest 用例。
- [界面测试](../../../UITests/GlideUITests.swift) 使用 `GlideCompatibilityQA` 和隔离安装。演示和预览使用 `com.songpeng.glide.v2preview`、`GLIDE_V2_FIXTURE=1`。目录和整理使用 `GLIDE_WORKSPACE_FIXTURE=1`、[本机 Jellyfin 测试服务](../../../Scripts/fixture_server.py) 和应用自带视频。
- [本地文件夹](Local.png) 验证从子目录直接跳回授权根目录，再搜索根目录和子目录里的视频。`testV3DirectoryAndBatchReview` 进入两层 Jellyfin 目录后返回媒体库，选择两个视频，用筛选隐藏它们，复核并移出一个，分别取消移动和删除，再取消筛选确认只剩另一个被选中。
- 首轮截图发现旋转方向的文字在 iPhone 上换成多行。改用方向图标和角度，完整方向留在菜单和旁白，并增加默认字号控件高度断言。超大字号下的分类改为菜单。
- Release 归档通过本地签名验证和 `Scripts/release_preflight.py --archive` 检查，应用和框架的调试符号 UUID 匹配。包标识为 `com.songpeng.glide`，版本 3.0.0，构建号 6。

iPhone 17 模拟器，iOS 26.3，分组通过以下 10 项界面测试。

| 范围 | 测试用例 |
| --- | --- |
| 观看和播放 | `testV3PreviewAndPlay`、`testWatchLineupStartsRequestedVideoAndReturns`、`testV3QueueJumpAndReturn` |
| 浏览与外观 | `testV3LibraryFiltersAndPlayback`、`testWorkspaceShortcutsAndLibraryLayout`、`testWorkspaceV2DarkAndAccessibility` |
| 路径与恢复 | `testV3LocalFolderJumpAndSearch`、`testWatchRecentFolderReopensAfterRestart` |
| 多选与整理 | `testV3DirectoryAndBatchReview`、`testWorkspaceV2CatalogAndInlineSelection` |

## iPad 布局

| 观看 | 片库 | 整理 |
| --- | --- | --- |
| ![iPad 观看](iPadWatch.png) | ![iPad 片库](iPadLibrary.png) | ![iPad 整理](iPadSelection.png) |

iPad Air 11 英寸（M4）模拟器，iOS 27.0，4 项界面测试通过。覆盖预览换片与播放、筛选和搜索后的播放范围、目录和批量复核、从完整队列播放并返回。

## 验收边界

本轮使用合成数据及原有演示视频，没有向真实 NAS 提交移动、旋转或删除任务，没有变更服务器插件。未实测 iOS 17 和真机。Beta 3 将重点验证真机长时间播放、弱网切换、内存压力和旧系统兼容性。
