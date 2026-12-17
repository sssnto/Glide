# Glide 3.0.0 Beta 13（17）

## Jellyfin 后台清理

在 Jellyfin 12.2 上安装 Glide Video Toolkit 1.4.0 并重启。管理员在「任务 → 空间清理」核对项目后一次提交。服务器确认接收后，退出 Glide 或断开手机网络均不影响任务。再次打开同一来源可查看进度和结果。停止后续清理时，已进入删除阶段的一组文件会先处理完。旧插件提供的清单仅可查看。

## 旋转后的原片

新版 Glide 发起的单个和批量旋转完成替换、校验并写入完成记录后，插件会删除本次原片副本。此操作不可撤销。历史备份仍需手动选择清理。旧请求、还原操作和 WebDAV 的处理方式保持不变。

## 本地回归

2026 年 12 月 17 日，服务端通过 150 项检查，覆盖重启恢复、重复提交、权限变化、停止、跳过已变更文件、两种旋转替换方式和异常保留。32 个视频和配套字幕的回收批次只写入两次文件管理记录。实际清理耗时取决于服务器、文件系统和介质。

Swift Testing 376 项和 XCTest 12 项通过。iPhone 17 与 iPad Air 11 英寸（M4）模拟器分别通过提交确认、退出后查看结果、停止清理与旧插件提示测试。测试使用本地模拟服务和样例文件，未操作私人媒体库。

## 复测

1. 运行 `GLIDE_WORKSPACE_FIXTURE=1 GLIDE_FIXTURE_PORT=8768 python3 Scripts/fixture_server.py`，在测试运行器中设置 `GLIDE_WORKSPACE_FIXTURE=1`。
2. 使用 GlideCompatibilityQA 在每台模拟器上串行运行 `testServerCleanupRequiresConfirmation` 和 `testServerCleanupStopAndLegacyPreview`。
3. 在 Jellyfin 测试环境用可丢弃的视频副本验证单个与批量旋转。确认新视频可播放、方向正确、历史备份仍在，且清理后不再出现本次备份的还原入口。
