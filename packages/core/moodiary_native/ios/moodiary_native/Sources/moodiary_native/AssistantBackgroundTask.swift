import Flutter
import UIKit

// 助手回复在后台生成时申请系统宽限期任务；到期由系统回调结束，进程随后可能被挂起。
final class AssistantBackgroundTask: AssistantBackgroundTaskApi {
  private var taskId: UIBackgroundTaskIdentifier = .invalid

  func setActive(active: Bool) throws {
    if active {
      begin()
    } else {
      end()
    }
  }

  private func begin() {
    guard taskId == .invalid else { return }
    taskId = UIApplication.shared.beginBackgroundTask(withName: "AssistantReply") { [weak self] in
      self?.end()
    }
  }

  private func end() {
    let id = taskId
    guard id != .invalid else { return }
    taskId = .invalid
    UIApplication.shared.endBackgroundTask(id)
  }
}
