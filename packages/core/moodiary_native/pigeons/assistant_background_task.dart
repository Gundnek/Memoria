import 'package:pigeon/pigeon.dart';

// iOS 后台宽限期任务：进入后台且有运行中会话时申请 beginBackgroundTask，
// 回前台、结束或系统到期时释放。
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/assistant_background_task.g.dart',
    dartPackageName: 'moodiary_native',
    swiftOut:
        'ios/moodiary_native/Sources/moodiary_native/AssistantBackgroundTask.g.swift',
    swiftOptions: SwiftOptions(includeErrorClass: false),
  ),
)
@HostApi()
abstract class AssistantBackgroundTaskApi {
  void setActive(bool active);
}
