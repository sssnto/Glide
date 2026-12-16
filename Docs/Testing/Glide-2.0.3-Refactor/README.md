# Glide 2.0.3（3）与 Glide Toolkit 1.3.1 验收记录

2026 年 12 月 16 日 · 本地候选版本 · 对照[上轮项目复盘](../Glide-2.0.2-2-Audit/README.md)

## Jellyfin 目录封面

目录用视频作封面时，旧逻辑只读取普通主图。旋转插件生成新预览后，目录仍可能命中旧图片。现在[目录组件](../../../Glide/Views/Theme.swift)会记录用作封面的视频，按[旋转队列](../../../Glide/Services/RotationQueueStore.swift)返回的已保存版本请求图片。回退旧方向也使用对应版本。其他版本的文件和无关视频不会替换该封面。

下图来自同一个 iPhone 模拟器页面和本机测试服务。第一张卡片用视频生成封面，另两张保留原图。测试期间没有退出页面或清缓存。

| 原图 | 旋转 90° 后 | 还原后 |
| --- | --- | --- |
| ![旋转前](before.jpg) | ![第一张封面横置](rotated.jpg) | ![还原后](restored.jpg) |

- 在前台按账号合并可见目录的状态查询。发现已提交的新版本时刷新。当前正在处理的项目约每 4 秒检查一次，空闲时约每 30 秒检查一次。下拉刷新也会重查代表视频。
- 独立目录主图优先。插件请求 Jellyfin 重新检查父目录图片，跳过锁定目录和媒体目录中自行提供的图片。Jellyfin 自身的图片生成结果和第三方客户端缓存需要在真实服务上确认。
- 复测时以 `GLIDE_WORKSPACE_FIXTURE=1 GLIDE_COVER_FIXTURE=1 python3 Scripts/fixture_server.py` 启动本地服务。用独立的 CompatibilityQA 包，在测试运行器启用同名变量并运行 `GlideUITests/testFolderCoverTracksRotationAndRestore`。用例切换模拟服务的旋转状态，比较目录截图，并检查预览请求。没有改动真实视频。

## 首次连接

| iPhone | iPad |
| --- | --- |
| ![iPhone 首次连接](phone_final.jpg) | ![iPad 首次连接](pad_final.jpg) |

入口直达 Jellyfin、Emby、SMB、WebDAV 对应的连接表单。导入文件与原位置访问分别说明。跨来源搜索可跳到网络目录，未构建全盘 SMB 或 WebDAV 索引。已有来源时继续进入观看工作区，从目录发起播放时带上队列和后续分页。任务按来源更新，最多并行查询三个来源。

## 进度与存储

同一个视频反复保存进度时，原路径重写片库快照，现路径将变化记录单独写入，并绑定对应快照。旧下载清单中的封面按条目迁移，文件写入后回读核对，失败时保留清单中的原图。

| 已有进度 | 剧集 | 写入完整快照 | 写入单片变更 |
| ---: | ---: | ---: | ---: |
| 20 | 0 | 2.56 ms | 1.77 ms |
| 200 | 0 | 7.70 ms | 1.54 ms |
| 200 | 1,500 | 28.45 ms | 1.83 ms |
| 2,000 | 1,500 | 50.12 ms | 1.77 ms |

[测量脚本](Compare.swift.txt) · [原始数据](performance.txt)。在本机上优化编译，预热 2 次，取随后 11 次的中位数。变更文件随上次快照以来有改动的影片数增长。这里只测本地存储开销，无法推断真机播放帧率或首帧耗时。

## 清理、还原与版本兼容

插件对当前视频和旋转结果做校验，清理执行前再次核对。当前文件缺失、被替换、无法确认关联时保护备份。取消还原后逐项保留未执行的项目。清理清单使用游标分页。旧插件无法证明旋转备份可安全删除时，客户端保留备份并提示升级。回收清理仍需手动确认。

## 测试范围

- Glide 2.0.3（3）Release 归档成功，最低系统版本 17.0。发布预检通过，归档内应用与框架的 dSYM UUID 匹配。Xcode 提示因工程未依赖 AppIntents 而跳过其元数据提取。
- Swift Debug 通过 321 个 Swift Testing 和 12 个 XCTest。Release 通过 320 个 Swift Testing 和 12 个 XCTest。有 1 个测试依赖仅限 Debug 的辅助方法。
- 插件通过 127 项检查，Release 编译无警告、无错误。本地测试包的 SHA-256 为 `7235028de9d6e587da45366f2523b6e584017cab4bb67226adefe197512e3ab0`。
- [GitHub 发布包 v1.3.1](https://github.com/sssnto/GlideToolkit/releases/tag/v1.3.1) 由 GitHub Actions 独立构建。通过[公开清单](https://raw.githubusercontent.com/sssnto/GlideToolkit/main/manifest.json)下载并通过全部 9 项检查，版本为 1.3.1.0，目标 Jellyfin 12.2.0.0。发布包的 SHA-256 为 `7580ca41f486a19c3f34efcff0f3d7d467f8d722609bbdea480413983a1a247e`。
- iPhone 17 模拟器验证首次连接、目录封面旋转及还原、跨来源任务概览和清理确认。iPad Air 11 英寸模拟器验证任务概览、清理确认并检查首次连接布局。
- 仍需在 Linux Jellyfin 12.2 上验证原生自动封面重建、真实 NAS 文件权限与多设备续播，并在真机上检查弱网、长时间播放和内存峰值。
