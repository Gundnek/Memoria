# AI 助手读取日记媒体（图片 + 音频）实现记录

日期：2026-12-17
范围：助手工具 `list_diary_media` / `read_diary_media` 在 assistant 侧返回真实媒体内容；MCP 侧语义与行为保持不变。
对应实施记录：`doc/实施记录.md` 第 44 条（媒体工具与图片）、第 46 条（音频转写与真机安装）。
相关方案：`doc/录音与音频扩展方案.md`（端侧转写选型依据）、`doc/构建说明.md`（打包环境与增量构建）。

---

## 1. 目标与结论

| 媒体 | 目标 | 现状 |
|---|---|---|
| 图片 | 让模型看到实际画面 | `read_diary_media` 把图片经 HEIF 解码（如有）后由 `fast_image` 重编码为长边 ≤1024 px、质量 80 的 JPEG（≤1 MB，源文件 ≤32 MB），以模型可见的图片块送入 provider；模型不接受图片时明确说明 |
| 音频 | 让模型获知内容（转写为文字），做不到时明确说听不到 | 端侧 `sherpa_onnx` + SenseVoice-Small int8 转写（模型 228 MB 按需下载），转写文本写入工具结果的 `transcript` 字段；模型未下载/解码失败/无语音时明确 `note`，禁止臆测 |
| 视频 / 附件 | 不假装能看/打开 | 仅返回元数据 + `attached:false` + 明确不可用 `note` |
| 体积 | 不撑爆上下文与聊天记录 | 图片 ≤1 MB 且不进 `ToolFinished` / 持久化工具结果；音频不发原始字节，只发转写文本（≤6000 字，截断标记 `transcriptTruncated`） |

---

## 2. 数据流

### 2.1 图片

```
read_diary_media(id,name)
  └─ _readAssistantMedia (surface=assistant)
       ├─ stat / 存在性 / 源文件大小检查
       ├─ HEIF？ctx.heifDecoder 解码
       ├─ fast_image probe + containToFile（JPEG，长边 1024，q80）
       └─ ToolResult(data{attached:true, attachedMimeType, attachedBytes, note}, media:[JPEG])
Dart AssistantToolSpec.dispatch
  └─ 含 media 时包成信封 {"__moodiaryToolMedia":1, "text": "<JSON>", "images":[{"data":"<b64>","mimeType":"image/jpeg"}]}
Rust fast_core/rust/src/llm/chat.rs
  ├─ parse_dispatch 解信封 → ToolOutput::content([Text, Image…])
  ├─ Anthropic Messages / OpenAI Responses：保留工具结果内 Image 块
  ├─ OpenAI 兼容 Chat Completions：工具结果不能带图 → Rewrite 为纯文本 + on_completion_call
  │    RequestPatch::history 在最后一条 assistant 消息前注入合成 user 图片消息
  └─ ToolFinished / 落盘工具结果永远只取 Text（无 base64），摘要显示「图片已附上」
```

### 2.2 音频

```
read_diary_media(id,name)（kind=audio）
  └─ _readAssistantAudio
       ├─ ctx.audioTranscriber（由 assistant 注入 speechTranscriberProvider）
       ├─ SpeechTranscriber.transcribeFile(path)
       │    ├─ 检查 SenseVoice 模型文件（model/ sensevoice-small-int8.onnx + .tokens.txt）
       │    ├─ AudioDecoderApi.decodeToPcm16k(path) → Kotlin MediaCodec / Swift AVAudioConverter
       │    │     → 16 kHz 单声道 float32 little-endian PCM
       │    ├─ SherpaSpeechBackend → Isolate.run → OfflineRecognizer(modelType=sense_voice,
       │    │     language=auto, ITN=true)，25 秒分段合并
       │    ├─ 6000 字截断 + path/mtime/size 内存缓存（8 条）
       │    └─ 失败码 modelMissing / audioMissing / audioUnreadable / engineFailed
       └─ 成功：data{attached:false, transcript:"…", transcriptTruncated:false, note:…}
          失败：data{attached:false, note:"…cannot hear…"}
助手摘要：transcript 非空 → toolMediaTranscribed「已转写」
```

---

## 3. 分模块改动

### 3.1 `packages/feature_base/moodiary_tools`
- `tool_def.dart`：新增 `ToolImageEncoder`、`ToolAudioTranscript`、`ToolAudioTranscriber`；`ToolContext` 增加 `acceptsImages`、`imageEncoder`、`audioTranscriber` 端口（测试可注入替身）。
- `media_tools.dart`：
  - `list_diary_media` / `read_diary_media` 的 surfaces 扩到 `{mcp, assistant}`，描述与 input schema 按 surface 分支（MCP 原样）。
  - 新增 `_readAssistantMedia`、`_prepareAssistantImage`、`_encodeInlineJpeg`、`_readAssistantAudio`。
  - 常量：`_inlineImageMaxEdge=1024`、`_inlineImageQuality=80`、`_maxInlineImageBytes=1 MB`、`_maxAssistantSourceBytes=32 MB`、`_maxAssistantAudioBytes=64 MB`。
  - 输出 schema 增加可选 `attached/attachedMimeType/attachedBytes/transcript/transcriptTruncated/note`。
- `pubspec.yaml`：`fast_image` 移到正式依赖。

### 3.2 `packages/feature/moodiary_assistant`
- `assistant.dart`：`AssistantChatRequest.acceptsImage`（默认 true，页面按 `_canSendImage` 传入）。
- `assistant_tool_definitions.dart`：`AssistantToolContext` 透传 `mediaStore/imageEncoder/audioTranscriber/acceptsImages/now` 并新增 `forRequest({acceptsImages})`；`assistantToolContext(ref)` 注入 `speechTranscriberProvider`，失败码映射为模型可读原因（含「设置 → AI → 语音转写下载模型」指引）。
- `assistant_tools.dart`：`AssistantToolSpec.dispatch` 把 `result.media` 封成 `__moodiaryToolMedia` 信封；摘要新增 `listDiaryMedia`、`readDiaryMedia`（已附上/已转写/仅元数据）。
- `assistant_defs.dart`：`AssistantTool` 增加 `listDiaryMedia`、`readDiaryMedia`；系统提示工具目录补充媒体规则。
- `assistant_tool_ui.dart`：新工具图标/标题/说明；`impl/rig_assistant.dart`：按请求构造上下文并改调 `spec.dispatch`。
- `pubspec.yaml`：新增 `moodiary_ml` 依赖。
- i18n：`assistant_{zh,en}.i18n.json` 新增工具标题说明与摘要文案。

### 3.3 `packages/foundation/fast_core/rust/src/llm/chat.rs`
- `parse_dispatch` 解 `__moodiaryToolMedia` 信封（单图字符上限、每结果最多 4 张、超大跳过）。
- `build_tools` → `ToolOutput::content([Text, Image…])`。
- `ToolObserver`：
  - `inline_tool_images`：Anthropic / Responses 保留图片块；Completions 在 `on_tool_result` 改写为纯文本并记录图片，`on_completion_call` 用 `RequestPatch::history` 注入合成 user 图片消息；保留最近 4 张 / 4 MB base64，超限丢最旧。
  - `ToolFinished.result` 只发文本块，base64 永不进入客户端事件与聊天记录。
- 新增 Rust 单测 6 项（信封解析、超大过滤、纯文本渲染、注入位置、裁剪上限）。

### 3.4 `packages/core/moodiary_native`
- 新增 `pigeons/audio_decoder.dart` 及生成物：`AudioDecoderApi.decodeToPcm16k(String path) -> Uint8List?`。
- Android `AudioDecoder.kt`：`MediaExtractor` + `MediaCodec` 解码，支持 16-bit/float PCM 输出；多声道混单声道 + 低通平均 + 线性重采样到 16 kHz float32；协程 IO。
- iOS `AudioDecoder.swift`：`AVAudioFile` + `AVAudioConverter` 同契约（未在 iOS 真机验证）。
- `MoodiaryNativePlugin`（Kotlin/Swift）注册；Dart 导出 `audio_decoder.g.dart`。

### 3.5 `packages/core/moodiary_ml`
- `speech_models.dart`：`speechModelCatalog`（SenseVoice-Small int8，228 MB）与 `SpeechModelManager`（HfHub 镜像下载、`.part` 管理、空/过小校验、删除、`ownsPartialDownload`）。
- `speech_backend.dart` / `sherpa_speech_backend.dart`：`SpeechBackend` 接口 + `sherpa_onnx 2.0.4` 实现（`Isolate.run` 内初始化并识别，25 秒分段）。
- `speech_transcriber.dart`：解码→转写管线、失败码、6000 字截断、内存缓存、串行队列。
- `ml_providers.dart` / `ml_providers.g.dart`：新增 `speechModelManagerProvider`、`speechBackendProvider`、`speechTranscriberProvider`。
- `model_storage.dart`：`liveModelFileNames()` 纳入语音模型文件；`pubspec.yaml` 增加 `moodiary_native`、`sherpa_onnx`。
- 测试：`speech_catalog_test.dart`、`model_storage_test.dart` 更新。

### 3.6 `mobile` 与构建
- 新增 `lib/app/settings/presentation/speech_model_page.dart`、`SpeechModelRoute`，设置 → AI 增加「语音转写」入口（模型下载进度/已下载/删除 + 模型下载源入口）。
- `storage_controller.dart`：存储清理识别语音模型 `.part`。
- `i18n/flutter/app_{zh,en}.i18n.json`：语音转写设置文案。
- `mobile/android/build.gradle.kts`：**两套 onnxruntime 共存修复**（见 §4）。

### 3.7 测试补充
- `moodiary_tools/test/tools/media_test.dart`：assistant 图片编解码/失败/HEIF 用例；音频转写成功、截断、模型缺失、无语音、转写器异常、未接入等用例。
- `moodiary_assistant/test/data/shared_tools_test.dart`：清单断言、媒体摘要、信封端到端（fake encoder）；`tool_tier_test.dart` 新工具 read 档。

---

## 4. 关键问题：两套 onnxruntime 同名冲突（已解决）

- `sherpa_onnx_android_*` 2.0.4 自带 `libonnxruntime.so`（1.28.2，导出 `OrtGetApiBase@VERS_1.28.2`）。
- `flutter_onnxruntime` 1.9.1 经 Maven 引入 `com.microsoft.onnxruntime:onnxruntime-android:1.28.0`（导出 `OrtGetApiBase@VERS_1.28.0`）。
- 现象：
  1. 只加 `pickFirsts` → `mergeNativeLibs` 或运行时启动崩溃；保留哪一份都会让另一方 `dlopen` 失败（`cannot locate symbol "OrtGetApiBase"` 或因 symbol version 不匹配），App 启动即闪退；
  2. 两套运行时本身 API 并不兼容（不同 symbol version 节点）。
- 解决：在 `mobile/android/build.gradle.kts` 中，给 `sherpa_onnx_android_*` 子项目的 `copy*JniLibsProjectOnly` 任务加 `doLast`：
  - 把该副本 `libonnxruntime.so` 等长改名为 `libonnx_sherpa.so`（`libonnxruntime.so` 与 `libonnx_sherpa.so` 均 17 字符）；
  - 同步改写其 SONAME 和 `libsherpa-onnx-c-api.so` / `libsherpa-onnx-cxx-api.so` 的 DT_NEEDED 字符串；
  - 保留 Maven 的 `libonnxruntime.so` 1.28.0 给 flutter_onnxruntime。
- 结果：APK 同时包含 `libonnxruntime.so`（28.6 MB）与 `libonnx_sherpa.so`（22.2 MB），两颗库各自按 SONAME 加载，App 启动正常。

---

## 5. 验证记录

- **静态**：`dart pub get`、`dart run build_runner`（moodiary_ml providers）、`dart run slang`；`dart format`；`flutter analyze --no-pub packages/core/moodiary_native packages/core/moodiary_ml packages/feature_base/moodiary_tools packages/feature/moodiary_assistant mobile` → No issues found；`dart tool/check_layers.dart` → 0 违规；`dart tool/check_generated.dart` → 通过。
- **Rust（图片管线）**：`cargo test --lib`（fast_core）45 passed；`cargo clippy --lib --tests -- -D warnings` 无警告。
- **构建**：按 `doc/构建说明.md` 环境与 `CARGO_TARGET_DIR=D:\dev\ct` 执行 `flutter build apk --release --flavor production --no-pub` → `app-production-release.apk` 63.7 MB（含 sherpa 与两套 onnxruntime）。
- **真机（Redmi onyx，Android 17，设备 df960608）**：
  - `adb install -r` 成功；App 启动进入首页，无崩溃；
  - 设置 → AI → 语音转写：下载 SenseVoice 模型成功（状态变「已下载」）；
  - 助手读取 12.16 日记录音：工具卡片显示「查看日记媒体内容 · 已转写」，助手基于转写文本发起修改正文确认请求（待用户确认）；
  - 图片读取与 OpenAI/Anthropic 各协议仍待人工点测（真机目前主要验证了音频链路与启动）。
- **未运行**：`flutter test` 受本机 sqlite3 native hook 找不到 `malloc.h` 与沙箱拦截 `reg.exe` 限制；另注 Windows 桌面 `sherpa_onnx_windows` DLL 内置旧版 ORT（1.17.1）无法用于本机 Dart 单测，不影响 Android 打包库。

---

## 6. 已知边界与未完成项

- 仅实现 `doc/录音与音频扩展方案.md` 中「AI 读取音频」核心链路；阶段 1/3/4 未做（阶段 2 的手动转写入口已部分落地：编辑器音频块工具栏「转文本」并插入正文，见实施记录 #56，不落库）：
  - `audio_meta` / `audio_transcripts` 持久化表与迁移（当前转写结果仅内存缓存、聊天记录中的工具结果文本会保存，但无附件库级转写存储）；
  - 音频卡片/附件库独立转写面板、助手工具卡全文预览、自动转写开关；
  - 转写文本并入语义索引；批量重命名等附件库能力。
- 音频转写为分段（25 秒）非流式识别；解码端上限 5 分钟、转写文本上限 6000 字，超限通过 `transcriptTruncated=true` 告知模型只能依据部分内容；源音频硬上限 64 MB。
- iOS 的 `AudioDecoder.swift` 已实现但未在 iOS 真机/构建验证。
- 模型下载为一次性 228 MB，当前设置页无取消按钮（沿用嵌入模型下载交互）；存储清理已保护 `.part`。

---

## 6.1 第二轮自查修复与优化评估（2026-12-17）

**已修复**

- 语音转写页布局：模型说明从卡片内移到卡片下方独立 footer，模型下载源单独成组，不再出现文字贴卡片顶/被分隔线切成一组的问题；下载中状态改为跟随 `SpeechModelManager.downloadProgress`（跨页面重建不丢进度），按钮加 tooltip。
- 模型下载健壮性：`SpeechModelSpec` 记录 `modelBytes` / `tokensBytes` 精确字节数，`isDownloaded` 按精确大小判定；下载完成后精确校验，残缺文件/旧坏文件自动删除重下；同一时间只允许一个下载（重复点击共享同一 future），失败自动清理 `.part`。
- 解码健壮性（Kotlin/Swift）：WAV/裸 PCM 轨道直接读取（`audio/raw` / `audio/pcm`，支持 16-bit / float / 8-bit），修复导入 WAV 无法转写的问题；解码循环增加 60 秒总超时与 3 秒无进度保护，避免损坏文件让工具调用挂死；解码时长上限 5 分钟并按 `KEY_DURATION` 预分配缓冲，结果带 `truncated` 标记回到 Dart，合并进 `transcriptTruncated`。
- 转写截断不再可能切在 UTF-16 代理对中间。
- 隐私文案修正：页面说明与下载确认明确「录音不上传，但助手使用转写时文本会发给所选模型服务」。
- 相关文件：`packages/core/moodiary_native/.../AudioDecoder.kt|swift`、`packages/core/moodiary_ml/lib/src/{speech_models.dart,speech_transcriber.dart,ml_providers.dart}`、`mobile/lib/app/settings/presentation/speech_model_page.dart`、`i18n/flutter/app_{zh,en}.i18n.json`、`packages/feature_base/moodiary_tools/.../media_tools.dart`。

**可以继续做（按价值排序）**

| 项 | 价值 | 说明 |
|---|---|---|
| 常驻转写 worker isolate 复用已加载模型 | 高（性能） | 当前每次 `transcribeFile` 在新 isolate 重新加载 228 MB 模型；多段音频/重复读取（未命中缓存）会重复耗时与内存峰值 |
| `audio_meta` / `audio_transcripts` 落表（方案阶段 1/2） | 高 | 转写结果跨重启复用、附件库可按转写搜索/筛选；需要 drift v5 迁移与仓库 |
| 音频卡片/附件库转写面板 + 助手工具卡预览（阶段 2） | 高（体验） | 目前用户只能看工具摘要「已转写」，看不到全文；支持复制/插入正文/重新转写更有用 |
| 长音频 VAD/按静音分段、后台队列与取消（阶段 2 余项） | 中高 | 现固定 25 秒切块可能切断词；5 分钟硬上限和工具同步等待可通过 VAD + 队列改善 |
| 转写文本进入语义索引（阶段 3） | 中 | 让「我上次说过……」能搜到录音内容 |
| 模型下载取消/断点续传/失败重试、仅 Wi‑Fi 提示 | 中 | 当前取消无入口、失败重下从头开始 |
| MCP 读取音频同样返回转写 | 中低 | 外部 AI 通过 MCP 也能读录音；复用同一 `SpeechTranscriber` |
| iOS 真机验证 `AudioDecoder.swift` | 按需 | Android 已验证；iOS 实现未真机编译验证 |
| 转写 tab/侧边栏批量重命名（阶段 4） | 低 | 与 AI 读音频无关，等附件库需求 |

**没必要/不建议做**

- 把 228 MB 模型打进 APK：包体暴涨、升级成本高；保持按需下载。
- 用系统 `SpeechRecognizer` 作为主路径：依赖系统服务、联网与厂商实现，离线/隐私不可控，仅可作未来兜底。
- 直接把原始音频塞给 LLM：工具结果协议无音频块，多数模型不支持，且 token 贵；转写文本通用且可控体积。
- 多语音模型目录/切换：当前 SenseVoice-Small 覆盖中/英/日/韩/粤，先把单模型链路稳定；多模型是维护成本。
- 转写结果云同步/备份：方案已定为派生数据，换模型可重建；扩同步协议不划算。
- 实时流式转写：日记录音是离线文件场景，收益低。
- 为 Windows 桌面 `sherpa_onnx` DLL 旧 ORT 写单测适配：不影响产品 Android/iOS，投入产出低。

## 7. 相关文件索引

- 实施记录：#44（`doc/实施记录.md`）、#46（`doc/实施记录.md`）
- 方案：`doc/录音与音频扩展方案.md`
- 构建：`doc/构建说明.md`
- 主要改动代码：
  - `packages/feature_base/moodiary_tools/lib/src/tools/{tool_def.dart,media_tools.dart}`
  - `packages/feature/moodiary_assistant/lib/src/data/{assistant.dart,assistant_defs.dart,assistant_tool_definitions.dart,assistant_tools.dart,impl/rig_assistant.dart}`
  - `packages/foundation/fast_core/rust/src/llm/chat.rs`
  - `packages/core/moodiary_native/{pigeons/audio_decoder.dart,android/.../AudioDecoder.kt,ios/.../AudioDecoder.swift}`
  - `packages/core/moodiary_ml/lib/src/{speech_models.dart,speech_backend.dart,sherpa_speech_backend.dart,speech_transcriber.dart,ml_providers.dart,model_storage.dart}`
  - `mobile/lib/app/settings/presentation/speech_model_page.dart`、`mobile/android/build.gradle.kts`
