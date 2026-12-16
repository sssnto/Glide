# 复测说明

在 Glide 仓库根目录运行。需要 Xcode Swift 工具链与 .NET 10 SDK。样本为 2026 年 12 月 16 日版本的白盒检查，文件以文本保存，避免加入应用编译。所有测量仅操作自动创建的临时样本，编译产物放在 `.build/reaudit`。无需真实媒体、服务器地址或账号。

| 文件 | 在测什么 | 未测什么 |
| --- | --- | --- |
| [Snapshot.swift.txt](Snapshot.swift.txt) | 实际 `LibrarySnapshot` 和 `RecoverableStore` 的保存及读取、清理列表筛选与排序 | SwiftUI 绘制、网络耗时、解码及设备帧率 |
| [Manifest.swift.txt](Manifest.swift.txt) | 保持行数不变，改变封面体积，使用相同快照实现只更新一行 | iOS 下载任务和完整离线数据模型 |
| [Cleanup.cs.txt](Cleanup.cs.txt) · [项目定义](Audit.csproj.txt) | 直接编译插件 Core 文件，提取当时 `CleanupSnapshot` 的判断，把就绪状态设为真，模拟日志保存、取消还原和响应体体积 | 完整控制器、鉴权、Jellyfin 附加校验、并发调度及实际删除 |

C# 样本显式设置提交还原时的 `RestoredBy`，再调用实际的取消和资格判断。输出中的 `client accepts` 仅表示是否满足 iOS 的响应体大小检查。复测修复版本时，必须同步核对 [CleanupSnapshot](../../../../Server/Jellyfin.Plugin.GlideToolkit/CleanupController.cs#L41) 与 [创建还原任务](../../../../Server/Jellyfin.Plugin.GlideToolkit/FileManagementJobs.cs#L65) 的逻辑。若这两处发生变化，应以真实控制器和任务执行器的集成测试为准。

## 复跑隔离实验

```sh
set -eu
evidence=Docs/Testing/Glide-2.0.2-2-Audit/Evidence
work=.build/reaudit
lib="$work/release-check/release"
swift build -c release -j 2 -Xswiftc -enable-testing --scratch-path "$work/release-check"
for measurement in Snapshot Manifest; do
    cp "$evidence/$measurement.swift.txt" "$work/$measurement.swift"
    swiftc -O -I "$lib" -L "$lib" -lGlideCore "$work/$measurement.swift" -o "$work/$measurement" -module-cache-path "$work/swift-cache"
    "$work/$measurement"
done
mkdir -p "$work/core-check"
cp "$evidence/Cleanup.cs.txt" "$work/core-check/Program.cs"
cp "$evidence/Audit.csproj.txt" "$work/core-check/Audit.csproj"
sdk=dotnet
if test -x .build/ToolkitTools/dotnet/dotnet; then
    sdk=.build/ToolkitTools/dotnet/dotnet
fi
"$sdk" run --configuration Release --project "$work/core-check/Audit.csproj"
```

[首轮输出](observations.txt) 中时间和字节数是样本值。随机标识、时间戳、系统缓存及存储负载会导致差异。第二轮独立编译复测时，200 条进度加 1,500 集写入中位数 30.30 ms，100 条离线记录带 32 KiB 封面为 37.54 ms，不带封面为 2.52 ms。两种文件状态异常和万条响应体超限均再次出现。

## Swift 测试

先在一个终端运行本地 WebDAV 样本服务，确认其监听 `127.0.0.1:8828`。

```sh
python3 Scripts/rotation_webdav_fixture.py
```

另一个终端依次执行以下命令。测试完成后停止样本服务。第二行的测试目标在本轮原始代码下出现编译错误，参见 [摘录](observations.txt)。

```sh
GLIDE_ROTATION_HTTP_FIXTURE=1 swift test -j 2
GLIDE_ROTATION_HTTP_FIXTURE=1 swift test -c release -j 2 --scratch-path .build/audit-core
```
