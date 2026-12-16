import 'package:pigeon/pigeon.dart';

// 安卓 AI 助手后台生成保活：specialUse 前台服务显示常驻通知，生成逻辑仍在 Dart 侧。
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/assistant_keep_alive.g.dart',
    dartPackageName: 'moodiary_native',
    kotlinOut:
        'android/src/main/kotlin/cn/yooss/moodiary_native/AssistantKeepAlive.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'cn.yooss.moodiary_native',
      includeErrorClass: false,
    ),
  ),
)
@HostApi()
abstract class AssistantKeepAliveApi {
  // 通知文案由 Dart l10n 传入。Android 12+ 后台启动受限时可能抛异常，由 Dart 侧捕获记录。
  void setKeepAlive(bool enabled, String notificationText, String channelName);
}
