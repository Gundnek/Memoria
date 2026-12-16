# AI 后台生成与多会话并行方案

日期：2026-12-17
对应：`doc/重构计划.md` 第三批 #1（AI 聊天退出页面后继续工作）
实施状态：阶段 0–7 已落地（2026-12-17），逐条改动与提交见 `doc/实施记录.md` 第 50 条。
范围：离开聊天页继续生成、App 退到后台继续生成、多会话并行、会话列表运行标记、后台写入类工具挂起待回页审批。

---

## 0. 需求与验收

### 0.1 已确认需求

- **离开聊天页**不终止生成；返回后可以看到完整消息、思考过程与工具记录。
- **App 退到后台**继续生成（平台允许的范围内，见 §2.5）。
- **多会话并行**：会话 A 生成中可以切到会话 B 再发一条，两者互不影响。
- **会话列表提示**：正在生成的会话显示转圈标记，只读，不提供页面外停止入口。
- **工具权限**：读取类工具照常自动执行；按当前权限模式需要确认的写入/修改类工具挂起，等用户回到聊天页放行。
- **页面内停止**：只有聊天页的「停止」按钮能取消当前会话的生成；停止后已生成部分照旧保留。
- 保留现有行为：重新生成、长度截断后的「继续」、自动标题、自动上下文压缩、手动压缩/恢复完整历史、引用笔记、图片、模型切换、权限模式、免责声明、附件与问答渲染。

### 0.2 明确不做

- **不处理 App 进程被杀后的恢复**：杀进程后运行中的回合丢失，只保留之前已落库的消息（与 `重构计划` 一致）。
- 不修改数据库 schema，不做会改变现有历史消息格式的迁移。
- 不改提示词内容、日志系统、工具定义与权限分级表本身。
- 不加多会话并发数量硬上限（由用户行为决定，不做队列限流）。
- 不新增页面外的「停止所有会话」入口；Android 常驻通知只做提示与打开 App，不放停止按钮。

### 0.3 影响面审查与不变量（实施前复核）

本改动只搬「生成回合的所有权」，以下既有业务必须保持逐项等价，实施时逐条核对：

| 业务 | 不变条件 | 保证方式 |
|---|---|---|
| 提示词缓存前缀 | `buildStableSystemPrompt` 输入、拼装顺序与字节完全不变；volatile 上下文仍走 `volatilePrefix` | 生成循环逐行搬迁，不重写；不改 `assistant_defs.dart` 的提示词与 `buildTurnContext` |
| 工具权限与审批 | 读取类照旧直接执行；权限模式 `confirm/auto/full` 的 `assistantToolNeedsConfirmation` 判定不变；只有 `run` 才执行；拒绝/跳过仍返回 skipped 结果 | 权限判定仍调用原函数；审批门只改「谁持有、何时计时」，桥接协议不动 |
| 审批中发送文本 | 先拒绝当前工具，再在回合结束后自动续发；多段文本按换行拼接 | 队列迁入控制器并保留合并规则；停止时把排队文本交还页面输入框（删除会话时丢弃） |
| 停止 / 重生成 / 继续 | 停止保留已生成部分并落库；重生成先移除尾部消息，新回复落库后清理旧回复；截断仅当 `finishReason == length` | 代次、`_staleReplyIds`、`_truncated`、`_finalizeStreaming` 语义原样迁入控制器，按会话隔离 |
| 自动标题 / 压缩 | 首次发送自动生成标题；回合结束后按阈值自动压缩；手动压缩/恢复完整历史；模型切换后也尝试压缩 | 标题/压缩仍调用原 controller 与 prompt；结果合并进**当时最新的**会话对象，避免覆盖并发更新的模型/引用字段 |
| 模型与引用笔记 | provider/model/推理级别按会话持久化；切换模型时的警告条件不变；引用笔记常驻会话、最多 10 篇 | 配置解析从 `_refreshReady` 原样抽出；运行期间该项禁用；后台回合用开始时快照 |
| 图片与历史渲染 | 模型不支持读图时历史图片降级为占位文本；工具记录只对 `replayResult` 允许的工具回放 | `_buildHistory` / `_withToolRecord` 原样搬迁，仅依赖配置快照 |
| 错误展示 | 错误码映射本地化，不按英文文本分类；未配置 key/ provider 提示保持 | 控制器用全局 `l10n` 取同一套文案；错误分类仍走 `assistantErrorCode` |
| 会话列表 | 会话按 `updatedAt` 倒序、今天/7 天/更早分组、滑动删除二次确认、排序刷新不变 | 运行标记只做额外内存态展示，不写库、不改排序字段 |
| 删除会话 | 仍需二次确认；删除后消息级联与列表刷新不变；正在生成的会话删除时不得有残留回调写库 | 列表删除改走注册表：先停控制器并标记已删除，再调用原 `ChatRepository.deleteSession` |
| 免责声明 / 隐藏助手 / 免 key 拦截 | 免责声明未同意不能发送；关闭助手后隐藏 tab 不变；缺 provider 时提示不变 | 这些判断仍留在页面入口；控制器只负责已开始的回合 |
| 锁屏与后台隐私 | 取消/暂停生命周期不改变 `AppLockObserver` 与 `MGlassPrivacyOverlay`；锁屏/遮罩下后台回合继续 | 后台协调器只做原生保活启停，不触碰路由、KV、锁屏逻辑 |
| 联网 / 记忆开关 | 联网默认关；关闭时工具从 `allowedTools` 剔除且提示词无联网段；记忆关闭时不注入记忆工具与事实数 | 回合开始时按原 KV 读取构建，测试/点测覆盖开关切换 |
| 其他功能与分层 | 不改 `moodiary_data` schema、`moodiary_tools`、日记/编辑器/同步/提醒/导出等包；不新增跨 feature 依赖 | 只改 assistant、mobile 组合根、core 的 `moodiary_native` 与 i18n；每阶段跑 `check_layers.dart` |
| 启动与性能 | 不增加冷启动工作量：注册表与后台协调器均为懒加载（仅首次进入聊天或存在运行时初始化）；空闲会话不保留控制器 | 注册表按需创建、空闲释放；不预热模型/网络 |
| 多会话并发 | 单个会话异常/停止/删除不影响其它会话；数据库写入仍走原有事务，不新增独立写连接 | 每会话独立流和代次；写库统一走 `ChatRepository`；错误只落在对应会话 |

补充约束：

- **后台快速离开时的建会话竞态**：用户点发送后立即返回，`_ensureSession` 仍在异步进行。控制器必须独立持有「发送中」状态直至会话创建/失败收尾；页面卸载不能使该过程半途而废，也不能让用户消息丢失。
- **页面重挂载**：如果控制器仍在运行，页面不能调用 `loadSession` 覆盖内存消息，也不能重复插入用户消息或重复生成标题；如果控制器已空闲释放，才从数据库加载。
- **审批挂起不阻塞其它会话**：A 会话等待审批期间，B 会话仍可正常生成、停止、删除；A 的审批计时与队列只跟 A 绑定。
- **Android 前台服务启动失败不影响生成**：Android 12+ 对后台启动前台服务有限制，生命周期回调中启动若被系统拒绝，必须捕获并记录，不得崩溃或终止回合；生成仍按进程存活继续，必要时用户回到前台即可。
- **工具有副作用时的并发**：两个后台会话同时调用写工具时，都需要审批（或用户设为自动/全放行），审批按会话分别出现；日记写入继续走现有 `moodiary_tools` 事务路径，不新增旁路写库。
- **控制器异常隔离**：控制器内部任何异常必须捕获并以错误消息形式落到该会话，不能让异常逃逸到注册表导致其他运行中会话被连带释放。

### 0.4 验收要点（来自重构计划）

| 场景 | 预期 |
|---|---|
| 发消息后立刻返回会话列表 | 列表该会话出现转圈；等待结束后转圈消失 |
| 后台结束后重新打开该会话 | 回复完整落库，标题/压缩状态正常 |
| A 会话生成中打开 B 会话发消息 | A、B 同时生成，各自流式内容互不串台 |
| 后台运行中触发需要确认的写工具 | 会话保持运行、工具等待；回到页面弹出审批卡片 |
| 回页后点确认 / 跳过 | 确认后继续执行；跳过则回给模型跳过结果并继续 |
| 后台运行中断网/报错 | 该会话落库错误提示，其他会话不受影响 |
| 读取类工具 | 后台直接执行，无需审批 |
| 联网总开关关闭 | 模型工具列表不包含搜索/读链接工具 |
| 离开页面时正处于审批等待 | 不自动拒绝；回页继续显示审批 |
| App 锁屏/后台隐私遮罩 | 后台生成不受影响，回前台正常解锁后状态仍在 |

---

## 1. 代码现状（已核对）

### 1.1 生成链路全部挂在页面 State

`packages/feature/moodiary_assistant/lib/src/presentation/assistant_page.dart`（约 3138 行）：

- `_AssistantPageState` 直接持有：
  - `_chat`（`AssistantChatController`，页面 `initState` 创建、`dispose` 销毁）
  - `_streamSub`、`_streamingMessage`、`_generation`、`_sending`
  - 思考计时：`_reasoningStart` / `_streamingReasoning` / `_thinkingMillis` / `_thinkingActive`
  - `_staleReplyIds`、`_truncated`、`_lastTurnInputTokens`、`_queuedText`
  - `_approvalGate`、`_approval`、`_approvalPreview`
  - `_sessionPermission`、`_attachedDiaryIds`、`_session`、模型/密钥解析结果
- `dispose()`（约 296-306 行）：`_approvalGate.declineAll()`、`_streamSub?.cancel()`、`_chat.dispose()` → 离开页面即终止生成并丢弃流式状态。
- `_gateTool()`（约 195-236 行）：`if (!mounted) return false;` → 页面卸载后所有待确认工具一律被拒绝；审批卡片 UI 也在页面。
- `_submit` / `_regenerate` / `_continueTurn` → `_generate()`（约 810-949 行）是唯一的生成循环，所有 `mounted` / `_generation` 守卫都绑定页面。
- `_ensureSession`（约 587-605 行）在首次发送时建会话并异步生成标题；`_generateTitle`、`_maybeCompact` 都带 `if (!mounted) return` 与 `_session?.id` 检查，离开页面后异步收尾也会被丢弃。
- `ChatSession` 持久化字段（provider/model/推理/引用/压缩）与 `ChatMessage` 持久化都通过 `ChatRepository`（keepAlive），底层能力本身可跨页面存活。

### 1.2 会话列表

- `AssistantSessionListPage` → `_SessionListView`（约 2800 行起）只按 `ChatRepository.sessionEvents` 刷新会话列表，没有任何运行时状态概念。
- `_SessionTile` 只有标题 + 时间，无运行标记。
- 删除会话直接调 `chatRepositoryProvider.deleteSession(id)`，不感知可能存在的运行中控制器。

### 1.3 工具审批

- `ToolApprovalGate`（`application/tool_approval.dart`）是按页面创建的 `Completer` 集合，默认 5 分钟超时自动拒绝。
- 工具分级：`AssistantPermissionMode.confirm` 下非读操作需确认；`auto` 仅破坏性操作需确认；`full` 全放行；`assistantToolNeedsConfirmation` 已统一分类。

### 1.4 原生后台能力

- `packages/core/moodiary_native` 已有 `BackgroundKeepAliveApi` + `McpKeepAliveService`（Android `specialUse` 前台服务，常驻通知 + 停止动作），目前仅服务 MCP；`BackgroundKeepAliveEvents` 是单例回调，直接复用会与 MCP 冲突。
- `mobile/android/app` 无自己的保活代码，权限/服务声明位于 `moodiary_native` 的合并清单（已有 `POST_NOTIFICATIONS`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`）。
- iOS 无任何后台任务封装；`Info.plist` 无后台模式声明。
- 生命周期相关：
  - `mobile/lib/main.dart` 的 `_EagerInitialization` 只预热自动同步与向量队列。
  - `mobile/lib/app/lifecycle/app_lock_observer.dart` 在 `paused`/`hidden` 时可能推入锁屏路由；只影响 UI 路由，不应影响生成。
- 依赖方向：`moodiary_assistant` 是 feature 层，平台保活编排放在 `mobile` 组合根更合适（mobile 可依赖 assistant 与 native，不破坏分层）。

---

## 2. 总体设计

### 2.1 所有权划分

```
AssistantPage (View：只做渲染/输入/滚动/配置选择)
      │ acquire / release
      ▼
AssistantSessionRegistry (keepAlive，管理 会话id -> 控制器、草稿、运行集合)
      │
      ▼
AssistantSessionController (每会话一个，ChangeNotifier)
  ├─ AssistantChatController（消息与流式占位）
  ├─ 生成回合：流订阅 / 代次 / 计时 / 截断 / token / 停止 / 重生成 / 继续
  ├─ 工具审批：ToolApprovalGate + pendingApproval（读自动、写挂起）
  ├─ 持久化：用户消息、最终回复、stale 回复清理、会话更新
  ├─ 自动标题 SessionTitleController
  ├─ 自动/手动压缩 ContextCompactionController
  └─ 会话运行配置解析（provider/model/key/能力/工具开关/引用/权限）
      │
      ▼
AssistantService / ChatRepository / LlmProviderRepository / MemoryRepository / 等
```

### 2.2 页面与控制器职责边界

| 归属 | 内容 |
|---|---|
| **页面（UI 局部状态）** | 输入框文本与焦点、滚动位置、输入框高度、待发送图片、展开面板、全屏输入页、模型选择器 UI、免责声明弹窗、审批预览的展示、toast、标题栏、状态 banner、`_turnWidgets` 缓存 |
| **会话控制器（运行时）** | `AssistantChatController` 消息列表、`ChatSession` 当前值、`isRunning`、流订阅与代次、流式占位/思考/工具调用/usage/截断、停止/重生成/继续、待审批请求、权限覆盖（原 `_sessionPermission`）、引用笔记列表（原 `_attachedDiaryIds`）、自动标题、自动压缩、手动压缩/恢复、所有消息落库与 stale 清理 |
| **注册表（应用级）** | 按 `sessionId` 持有控制器；页面 attach/detach 计数；草稿会话提升为正式会话后注册；空闲且无页面引用且无后台收尾任务时释放；维护「运行中会话集合」通知；删除会话时先停后删 |

**关键原则：生成回合的所有权离开页面 State。** 页面 `dispose` 只做 detach + 释放自己的 UI 资源（输入框、滚动、焦点、图片选择等），不再取消流、不再 `declineAll`、不再销毁 `AssistantChatController`。

### 2.3 控制器生命周期

1. 打开已有会话：`registry.acquire(sessionId)`。
   - 命中已有控制器：直接复用，不重新从数据库加载（避免覆盖正在流式写出的占位消息）。
   - 未命中：新建控制器，加载会话与消息、同步压缩/模型切换提示条目；attach 计数 +1。
2. 新会话（无 `sessionId`）：`registry.acquireDraft()` 创建草稿控制器；发送时创建 `ChatSession` 并通过回调注册到注册表，绑定 `sessionId`。
3. 页面返回/离开：`release`，attach 计数 -1。控制器仍满足「运行中」或「有待审批」或「有收尾任务（标题/压缩）」则保留；否则销毁并从注册表移除（消息已落库，下次打开重新加载）。
4. 生成结束且页面仍打开：控制器保留（页面引用计数 > 0），可继续发送/重生成；页面离开后才释放。
5. 删除会话（仅从会话列表发起）：注册表先 `stop` 该会话控制器（取消流、拒绝待审批、标记已删除，阻止后续写库），再从 `ChatRepository` 删除会话并移除控制器。
6. 会话内操作：停止 / 重生成 / 继续只作用于该会话控制器，不影响其它会话。
7. 收尾任务：自动标题、自动/手动压缩这类异步任务在生成结束后可能还没完成；在此期间控制器仍被注册表保留，完成后才按引用计数释放。
8. App 退到后台不会触发 `release` 或销毁控制器；进程被杀后内存态丢失（不做恢复，见 §3.4）。

### 2.4 工具审批流程

- 审批门（`ToolApprovalGate`）由会话控制器持有，不再属于页面；`_gateTool` 里原有的 `!mounted` 判断删除。
- 工具调用到达时：
  1. 用当前会话生效的权限模式与 `assistantToolTier` 判定；不需要确认（读取类，以及 `auto`/`full` 下对应档位）直接返回放行。
  2. 需要确认：控制器记录 `pendingApproval = ToolApprovalRequest` 并通知监听者，然后等待审批门的 `Completer`。
  3. 页面挂载时观察到 `pendingApproval`，沿用现有 `buildToolApprovalPreview` 生成预览并渲染审批卡片；点确认/跳过调用控制器 `resolveApproval(bool)`；结果原样走现有桥接协议（只有 `run` 放行）。
- 页面卸载时：不调用 `declineAll`，不改变 `pendingApproval`；流与审批等待保持挂起，会话仍算「运行中」。
- 页面重新挂载：从控制器读取仍存在的 `pendingApproval`，重新生成预览并再次展示卡片；用户可确认或跳过。
- 超时策略：仅当至少一个聊天页挂载在该会话上时启用原有 5 分钟超时；页面离开时暂停/取消计时；回页后重新计时。后台挂起期间不自动拒绝。
- 显式拒绝路径：聊天页点「停止」、删除会话、用户点「跳过」时调用 `declineAll` / `resolve(false)`。
- 审批等待期间用户再次发送文本（只可能在页面挂载时）：沿用现有行为——拒绝当前工具调用，并把文本放入控制器队列；当前回合结束后用同一轮配置快照自动续发。队列随控制器存活，不随页面丢失。
- 预览内容属于 UI 派生数据，不持久化、不进数据库；重新挂载时按待审批请求重建。

### 2.5 后台执行与平台边界

- Dart 层不因页面销毁或 App 生命周期变化取消流：离开页面即可继续生成；App 退后台后，只要进程仍在运行，流与定时器继续工作。
- Android 在后台且有运行中会话时启动独立前台服务保活（常驻通知只提示、可点开 App，无停止按钮）；回前台或全部结束即停止。
- iOS 在后台且有运行中会话时申请系统宽限期任务；宽限期通常约 30 秒（由系统决定），到期后进程被挂起，回到前台再续接；若连接已断则按错误落库并可重生成/继续。iOS 不申请不相关的后台模式。
- 详细原生方案见 §3。

### 2.6 会话列表与多会话并行

- 注册表维护运行中会话集合，状态变化时通知会话列表；`_SessionTile` 在运行中会话标题与时间之间显示小转圈（只读，不承载停止操作），点击仍进入会话页。
- 列表仍监听 `ChatRepository.sessionEvents` 刷新标题、时间与排序；运行标记是独立的内存态，不写数据库。
- 多会话并行：注册表按 `sessionId` 分别持有控制器；A 会话运行中可打开 B 会话并发送，B 创建自己的控制器与流；两个会话的生成代次、审批、思考计时、标题、压缩完全隔离。
- 打开一个正在后台生成的会话时，复用其控制器和已有流式消息，不从数据库重读覆盖；打开普通空闲会话才从数据库加载。

### 2.7 持久化与数据库

- **不改 schema**：运行状态、运行中会话集合、待审批请求全部是内存态；`ChatSession` / `ChatMessage` 现有字段足够表达历史。
- 落库时机保持现状：
  - 用户消息在会话确定后立即落库；
  - 助手回复在正常结束、报错、用户停止时以 settled 状态落库；
  - 重生成的旧回复 id 通过控制器持有的 `_staleReplyIds` 在新回复落库后清理；
  - 自动标题、自动/手动压缩完成后立即 `upsertSession`。
- 每次 `addMessage` / `upsertSession` 触发的 `sessionEvents` 会让会话列表刷新时间并重排，保持现有行为；运行标记由注册表独立通知，不依赖数据库。
- **不做运行中逐段增量落库**（与「不含杀进程恢复」一致）：未完成回复只在内存中，正常结束/停止/报错时落库。Android 前台服务降低后台被杀概率；iOS 挂起不杀进程，恢复后内存仍在。

### 2.8 并发模型

- 每个会话独立一个 `AssistantSessionController`，各自持有流订阅、`_generation`、审批 `Completer`、思考计时、配置快照，互不读取对方状态。
- 两个会话同时生成允许并行；`ChatRepository` 的 Drift 写入按原有事务串行化，不会破坏单条消息一致性；`session.updatedAt` 取较大值，后写覆盖顺序按实际时间即可。
- 自动标题/压缩在各自会话控制器内执行，独立调用 `AssistantService.chat`；`SessionTitleController` / `ContextCompactionController` 的 `_inFlight` 也按会话实例隔离。
- 运行配置在一次回合开始时快照（provider/model/key/推理/工具开关/引用/权限/容量），后台回合不被其他会话的模型选择或全局 KV 变更干扰；页面重新进入后展示的是会话已持久化的模型配置。

---

## 3. 平台后台执行细节

### 3.1 Dart 层（跨页面 + App 退后台的基础）

- `AssistantBackgroundCoordinator`（放在 `mobile/lib/app/lifecycle/`，组合根）：
  - 监听注册表的「是否有会话运行中」与 `AppLifecycleListener`（`onResume` / `onPause` / `onHide`）。
  - 进入后台：若运行中会话数 > 0，请求平台保活；不取消任何流、不暂停状态机。
  - 回到前台：结束平台保活；页面与列表从控制器当前状态自然恢复（流式条目继续更新）。
  - 运行中会话数变为 0：结束平台保活。
- App 锁屏（`AppLockObserver` 推 `LockRoute`）只是路由覆盖，不影响控制器与流；解锁返回后继续显示后台生成内容。
- 后台隐私遮罩（`MGlassPrivacyOverlay`）行为不变。

### 3.2 Android 前台服务

- 新增独立的保活服务与 pigeon API（**不复用** MCP 的 `BackgroundKeepAliveEvents` 单例，避免抢占 MCP 的停止回调）：
  - pigeon：`packages/core/moodiary_native/pigeons/assistant_keep_alive.dart`，提供 `setAssistantKeepAlive(bool enabled, String notificationText, String channelName)`（无停止按钮；点击通知打开 App）。
  - Kotlin：`AssistantKeepAliveService`，`foregroundServiceType="specialUse"`，独立通知渠道与通知 id（避开 MCP 的 4201）；`stopWithTask=true`；运行期间调用 `startForeground`。
  - 清单：在 `moodiary_native` 的 AndroidManifest 增加 service 声明与 `PROPERTY_SPECIAL_USE_FGS_SUBTYPE` 说明（权限沿用现有 `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SPECIAL_USE` / `POST_NOTIFICATIONS`）。
- 通知文案走 `moodiary_i18n`（新增 key：通知内容、渠道名），由 Dart 传入；通知只读提示、无停止操作（符合「不需要页面外停止入口」）。
- 启动/停止时机：App 进入后台且存在运行中会话时启动；回到前台或全部结束时停止。Android 12+ 限制后台启动前台服务：启动失败只记录日志不抛出、不终止生成；若真机上出现后台过渡瞬间被拒的情况，再调整为「回合开始于前台时预启动服务」。
- 通知权限：不新增强制弹窗。Android 13+ 未授权时前台服务仍可运行（系统任务管理器可见），不阻塞生成；已有通知权限时正常显示常驻通知。
- 限制：OEM 省电策略仍可能影响；不要求用户开电池白名单（与 MCP 的保活设置互不耦合）。

### 3.3 iOS 后台宽限期任务

- 新增 pigeon API（`packages/core/moodiary_native/pigeons/assistant_background_task.dart`）→ Swift 实现基于 `UIApplication.shared.beginBackgroundTask(withName:expirationHandler:)` / `endBackgroundTask`。
- 进入后台且存在运行中会话：申请一个后台任务；回前台或全部结束：结束后台任务；系统到期回调中结束任务（随后进程被挂起）。
- **如实边界**：iOS 不提供通用长时后台执行；系统通常给予约 30 秒宽限期（以系统实际为准）。宽限期内生成继续；到期后进程挂起，流停止推进；回到前台后：
  - 连接仍在则流继续收尾；
  - 连接已断则按现有错误路径落库错误，用户可点「继续」或「重新生成」。
- 不申请音频/定位/蓝牙等不相关后台模式（避免滥用与审核风险）。

### 3.4 不做杀进程恢复

进程被杀后：内存中的运行状态、流式占位、待审批请求全部丢失；会话消息只保留已落库内容。不引入「恢复未完成回合」或断点续传。

---

## 4. 文件改动清单

| 文件 | 改动 |
|---|---|
| **新增** `packages/feature/moodiary_assistant/lib/src/application/assistant_session_config.dart` | 从页面 `_refreshReady` 抽出的会话级配置解析：provider/key 解析、模型预设、能力（tools/attachment）、推理级别、上下文上限/maxTokens；页面与控制器共用 |
| **新增** `packages/feature/moodiary_assistant/lib/src/application/assistant_session_controller.dart` | 会话运行时控制器：消息、生成循环、停止/重生成/继续、审批门、标题、压缩、落库、stale 清理、配置快照、草稿绑定 |
| **新增** `packages/feature/moodiary_assistant/lib/src/application/assistant_session_registry.dart` | 应用级注册表（keepAlive）：按 sessionId 管理控制器、草稿创建/提升、attach/detach、运行中集合通知、删除前停止 |
| 修改 `application/tool_approval.dart` | 支持「仅当前台页面挂载时计时」与后台挂起；明确 `declineAll` 在停止/删除时触发 |
| 修改 `assistant_providers.dart`（+ `.g.dart`） | 暴露注册表、运行中数量/集合等 provider；控制器依赖通过 provider 注入 |
| 修改 `presentation/assistant_page.dart` | 大幅瘦身：删除页面内生成状态与流订阅，改为 acquire/release 控制器；保留 UI 局部状态；审批卡片从控制器读取待审批请求；处理回页重挂审批预览；删除/停止等行为接控制器 |
| 修改 `presentation/assistant_page.dart` 内 `_SessionListView` / `_SessionTile` | 监听注册表运行集合；运行中会话显示小转圈（只读）；删除会话走注册表先停后删 |
| **新增** `mobile/lib/app/lifecycle/assistant_background_coordinator.dart` | 组合根监听运行中会话数 + App 生命周期，调用 Android/iOS 原生保活接口 |
| 修改 `mobile/lib/main.dart` | `_EagerInitialization` 挂载后台协调器 |
| **新增** `packages/core/moodiary_native/pigeons/assistant_keep_alive.dart` + 生成物 | Android 前台服务 pigeon API |
| **新增** `packages/core/moodiary_native/android/.../AssistantKeepAliveService.kt` | Android 前台服务实现 |
| 修改 `packages/core/moodiary_native/android/src/main/kotlin/.../MoodiaryNativePlugin.kt`、`AndroidManifest.xml` | 注册新 API 与 service |
| **新增** `packages/core/moodiary_native/pigeons/assistant_background_task.dart` + Swift 实现/生成物 | iOS 后台宽限期任务 API |
| 修改 `i18n/flutter/assistant_{zh,en}.i18n.json` + slang 生成物 | 后台通知文案、渠道名（以及其他新增 UI 文案，如有） |
| 修改 `doc/README.md`、`doc/实施记录.md` | 登记方案与逐条实施记录（遵循工作树现状，见 §6） |

> 提示词、工具定义、数据库 schema、日志系统不在改动范围。

---

## 5. 分阶段实施与提交计划

每个阶段结束后本地验证并**只提交本阶段文件**（工作树中已有的 `web_*.dart`、`web_tools_test.dart`、`实施记录.md` 旧改动与 `.zcode/` 未跟踪目录不纳入、不清理）。提交信息采用仓库现有 Conventional Commits 风格。

### 阶段 0：方案文档

- 写入 `doc/AI后台生成方案.md`、更新 `doc/README.md` 索引。
- 提交：`docs(assistant): AI 后台生成与多会话并行方案`
- 验证：文档审阅。

### 阶段 1：抽出会话配置解析（无行为变化的前置重构）

- 新增 `assistant_session_config.dart`，把页面 `_refreshReady` 中 provider/key/模型/能力/推理/容量解析收敛到可复用对象。
- 页面改为使用该解析器；输出与现有行为一致。
- 提交：`refactor(assistant): 抽离会话级配置解析，供页面与运行时共用`
- 验证：`dart format`、`dart analyze`（assistant + mobile）、`dart tool/check_layers.dart`；人工回归模型选择、缺 key 提示、切换 provider。

### 阶段 2：会话运行时控制器接管生成（离开页面继续生成 + 后台审批挂起）

- 新增 `AssistantSessionController` 与 `AssistantSessionRegistry`；把 `_generate` 及其回调、停止/重生成/继续、思考计时、usage、截断、stale 清理、用户消息与最终回复落库、自动标题、自动/手动压缩/恢复完整历史全部迁入。
- 工具审批：
  - 控制器持有 `ToolApprovalGate`；读取类按现有规则直接放行；需确认的工具写入控制器 `pendingApproval`。
  - 页面挂载时渲染审批卡片并生成预览；卸载不拒绝；回页重新展示并恢复审批预览。
  - 定时策略：仅页面挂载时启用原有 5 分钟超时；离开页面暂停计时；回页重新计时。
  - 页面挂载时输入并发送会按原逻辑「拒绝当前审批并排队该文本」，队列也迁入控制器（使用本轮配置快照自动续发）。
  - 停止/删除会话显式 `declineAll`。
- 页面改为 acquire/release；`dispose` 不再取消流/销毁 chat；新会话草稿发送后创建会话并注册。
- 提交：`feat(assistant): 会话生成迁入运行时控制器，离开聊天页继续生成`
- 验证：`dart format`、`dart analyze`、`check_layers`、`check_generated`（如涉及生成物）；人工点测：
  - 发消息后立即返回再进入，回复继续完成并落库；
  - 审批等待时返回再进入，审批卡片恢复，确认/跳过均生效；
  - 停止、重生成、继续、自动标题、自动压缩、手动压缩/恢复、引用笔记、图片、模型切换、权限模式回归正常。

### 阶段 3：多会话并行 + 会话列表运行标记

- 注册表完整支持按 `sessionId` 多控制器并行；草稿会话提升后正确登记；页面 attach 到运行中会话不重载数据库消息。
- 会话列表监听运行集合，在 `_SessionTile` 显示只读转圈（运行中才显示）；标题/时间仍按 `sessionEvents` 刷新。
- 删除运行中会话：注册表先 stop + decline 审批，再删库并移除；防止残留流写回已删会话。
- 提交：`feat(assistant): 会话列表运行标记与多会话并行隔离`
- 验证：人工点测 A/B 两会话同时生成、切换进出、分别停止/重生成、删除运行中会话；回归列表分组/排序/删除确认。

### 阶段 4：App 退后台（Dart 生命周期编排）

- 新增 `mobile` 侧 `AssistantBackgroundCoordinator` 并挂载到 `_EagerInitialization`；监听运行中会话数与 App 生命周期；进入后台不取消流，回前台自然恢复。
- 先接 Dart 状态编排（原生保活在阶段 5/6 接入），保证不依赖原生也不影响现有行为。
- 提交：`feat(assistant): 退到后台保持生成状态，回前台自然续接`
- 验证：`dart analyze`（assistant + mobile）；人工点测后台短时切换、锁屏/解锁、隐私遮罩、断开/恢复网络时的错误落库。

### 阶段 5：Android 前台服务保活

- 新增 pigeon API、Kotlin service、清单声明、注册插件；Dart 协调器在「后台且有运行中会话」时启动、回前台/全部结束时停止；通知文案接入 i18n。
- 提交：`feat(assistant): Android 后台前台服务保活，退到后台继续生成`
- 验证：`fvm dart tool/task.dart pigeon` 生成后提交生成物；`dart analyze`；人工真机点测（Android 13+ 与低版本各一台/一次）：
  - 生成中退后台，通知出现；等待完成后通知消失；回 App 内容完整；
  - 全部结束自动停服务；杀进程后无残留通知（`stopWithTask`）；
  - 未授权通知权限时仍能继续（系统任务管理器可见），不崩溃；
  - 不干扰 MCP 自带保活与停止按钮。

### 阶段 6：iOS 后台宽限期任务

- 新增 pigeon API 与 Swift 实现；协调器在后台且有运行中会话时申请任务，回前台/结束/到期时释放。
- 提交：`feat(assistant): iOS 后台宽限期任务，退后台在系统窗口内继续生成`
- 验证：`fvm dart tool/task.dart pigeon`；`dart analyze`；人工真机点测：
  - 退后台宽限期内继续输出，回前台内容完整；
  - 超过宽限期挂起后再回前台：连接仍在则继续，否则错误落库且可继续/重生成，不崩溃；
  - 未运行会话时不申请后台任务。

### 阶段 7：文档与收尾

- 更新 `doc/实施记录.md`（逐条记录改了什么/为什么/验证/提交）、必要时更新 `doc/README.md` 状态。
- 提交：`docs(assistant): 记录 AI 后台生成与多会话并行实施`
- 注意：`doc/实施记录.md` 当前已有并行未提交改动，提交前需确认处理方式（见 §6）。

---

## 6. 风险与对策

| 风险 | 说明 | 对策 |
|---|---|---|
| 大规模搬迁页面状态导致回归 | `assistant_page.dart` 约 3138 行，生成、审批、压缩、标题、模型状态交织 | 阶段 1 先抽配置解析；阶段 2 只搬生成/审批/持久化，UI 专有状态原样留在页面；每阶段 analyze + 人工点测；保持提示词与流事件处理逐行等价 |
| 代次串台 | 原 `_generation` 是页面级；多会话并行必须按会话隔离 | 代次、流订阅、审批门、计时、stale ids、队列全部收进单个会话控制器；注册表按 id 隔离 |
| 页面退出时审批被误拒 | 原 `_gateTool` 的 `!mounted` 返回 false、`dispose` 的 `declineAll` | 审批门移到控制器；页面 dispose 不调用 decline；仅在停止/删除/显式跳过时拒绝；超时只在页面挂载时计时 |
| 背景完成时页面不在导致标题/压缩/提示条目丢失 | 原逻辑有 `mounted` 守卫 | 标题/压缩/通知条目派生移入控制器；页面挂载时从控制器/会话同步 |
| 重复加载运行中会话 | 重进页面从 DB 加载会覆盖流式占位 | 注册表优先返回已有控制器；只在未命中时加载数据库；加载前检查 sessionId |
| 多会话写库互相影响 | 两个后台回合同时写 `chat_messages` / `chat_sessions` 或日记工具 | Drift 事务串行；每会话消息 id 独立；日记写入工具按现有事务与审批规则执行；`updatedAt` 取较新时间 |
| 删除运行中会话 | 流结束后可能写回已删会话 | 删除走注册表：先 decline 审批 + 取消流 + 标记已删除，再删库；控制器写库前检查是否已删除/已停止 |
| Android 前台服务与 MCP 冲突 | 原 `BackgroundKeepAliveEvents` 单例被 MCP 占用；service 广播/通知 id 共用 | 为 AI 建独立 pigeon API、独立 service、渠道与通知 id；不改 MCP 现有路径 |
| Android 系统限制/OEM 杀后台 | 后台启动 FGS 时机、Android 13 通知权限、省电策略 | 在进入后台生命周期时立即启动；不强制申请权限；`stopWithTask=true`；真机验证；不承诺绕过 OEM 省电策略 |
| iOS 后台时间受限 | iOS 无通用长时后台网络执行 | 只申请系统宽限期任务，不滥用后台模式；超时挂起后回前台按流错误/继续处理；在文档与交付说明里明确限制 |
| 本机测试环境受限 | 仓库已知 `flutter test` 在本机受 native hook/MSVC 影响，原生代码需真机构建验证 | 以 `dart analyze` + `check_layers` + `check_generated` + 人工真机点测为准，结论如实标注；原生构建只按 `doc/构建说明.md` 增量方式，不 `flutter clean`、不全量冷构建 |
| 工作树已有脏改动 | `web_page.dart`/`web_search.dart`/`web_tools.dart`/`web_tools_test.dart`、`doc/实施记录.md` 已有未提交改动；`.zcode/`、`mobile/.zcode/` 未跟踪 | 每个阶段只 `git add` 本阶段明确文件，绝不 `git add -A`；不改动/不清理无关改动；`实施记录.md` 的提交方式在执行到阶段 7 前与你确认（或等并行改动落地后再提交） |

---

## 7. 需要确认的默认决策

以下按推荐默认写入方案；如无异议，按此实施：

1. **后台审批超时**：后台挂起不计时，回聊天页后重新给 5 分钟；停止/删除会话/显式跳过才拒绝。
2. **Android 通知**：仅 App 退到后台且存在运行中会话时显示；只做提示与点击打开 App，无停止按钮；不新增权限弹窗。
3. **iOS 限制**：接受系统宽限期（通常约 30 秒）；到期挂起，回前台能续则续、失败则按错误落库并可重试/继续；不申请特殊后台模式。
4. **运行中增量落库**：不做（与「不含杀进程恢复」一致）；仅在结束/停止/报错时落库。
5. **`实施记录.md`**：文件已有并行未提交改动，实施期间只追加我们的条目但先不把整文件混入阶段提交，最后确认如何处理（或该文件改动落地后再补提交）。
