# Glide 3.0.0 Beta 14（18）

## 家庭视频目录封面

在 Glide 浏览目录时，即使 Jellyfin 返回了旧封面，应用也会核对已经保存的旋转和还原记录。原图加载较慢时，不会覆盖已取得的新版预览。

配合 [Glide Video Toolkit 1.4.1](https://github.com/sssnto/GlideToolkit/releases/tag/v1.4.1)，Glide 优先显示本层最近保存的视频画面，必要时再查子目录。当前账号的历史旋转记录在原片副本清理后仍可使用。锁定的目录和外部提供的图片会保留。旧版插件 1.4.0 的查询范围为目录最近的最多 20 个视频。

修正仅影响 Glide 内的预览，不会改写视频或 Jellyfin 的封面文件。找不到可用记录时仍显示原图。

## 回归结果

2026 年 12 月 17 日，iPhone 17 和 iPad Air 11 英寸（M4）模拟器各通过 3 项界面测试。覆盖已有横图的历史目录、同屏锁定目录、旧插件兼容，以及停留在当前页面时的旋转与还原。服务端 157 项检查、Swift Testing 376 项和 XCTest 13 项通过。使用本地测试服务和示例视频，未操作私人媒体库。

## 复测

运行 `GLIDE_COVER_FIXTURE=1 GLIDE_WORKSPACE_FIXTURE=1 GLIDE_FIXTURE_PORT=8768 python3 Scripts/fixture_server.py`，在 GlideCompatibilityQA 测试运行器中设置 `GLIDE_COVER_FIXTURE=1`。在每台模拟器上串行运行以下测试，避免共享模拟服务的状态互相干扰。

- `testFolderCoverTracksRotationAndRestore`
- `testHistoricalCoversOnLegacyToolkit`
- `testHistoricalCoversWithExistingPrimary`
