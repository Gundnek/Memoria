# 项目文档索引

本仓库是 moodiary 的独立副本，与上游 `ZhuJHua/moodiary` 无关联，不同步上游更新。

本文件是全部文档的入口。文档按用途分三类：**本目录的**、**必须留在原地的**、**随包就近的**。

---

## 一、`doc/` 目录（可自由增删）

| 文件 | 内容 |
|---|---|
| [产品调研-2026-12-16.md](产品调研-2026-12-16.md) | 同类产品/服务与开源仓库调研：AI 日记、随身采集硬件（含 Looki L1、OPPO 心力球）、智能眼镜、屏幕记忆、国内语音笔记；含价格、规模、隐私做法、空白位与对本项目的建议。 |
| [开源仓库调研-2026-12-16.md](开源仓库调研-2026-12-16.md) | 相关开源仓库逐项调研（链接、星数、许可证、技术栈、最近推送）：桌面记忆/时间线、时序记忆层、端侧语音、相册与端侧视觉、笔记/日记、本地模型与向量检索；含选型三档清单、AGPL-3.0 许可兼容速查与模型权重风险。 |
| [录音与音频扩展方案.md](录音与音频扩展方案.md) | **当前 2.0（2026-12-19 修订版）**：§3.0 收敛后的 A 常驻转写 worker、B `audio_meta`/`audio_transcripts` 两表（schema v6）、C 最小转写面板（编辑器+详情页）、D 模型下载取消/重试、E 低风险收尾 **已全部落地**（实施记录 #60–#64）；原 P0–P3 其余项（语义索引、VAD/队列、自动转写、摘要、MCP、附件库整理）暂缓或不做；1.0 原文归档于 [录音与音频扩展方案-v1.0.md](录音与音频扩展方案-v1.0.md)。 |
| [录音与音频扩展方案-v1.0.md](录音与音频扩展方案-v1.0.md) | 旧版方案归档（2026-12-16）：初始选型、四阶段计划与待确认项。 |
| [AI读日记媒体实现记录.md](AI读日记媒体实现记录.md) | 助手读取日记媒体（图片 + 音频）的落地记录：数据流、模块改动、SenseVoice 端侧转写接入、两套 onnxruntime 共存修复、构建与真机验证、未完成项。 |
| [AI后台生成方案.md](AI后台生成方案.md) | **已落地（2026-12-17）**：AI 对话后台生成与多会话并行：需求与验收、页面/控制器/注册表所有权拆分、工具审批后台挂起与回页放行、Android 前台服务/iOS 宽限期平台边界、分阶段提交计划与风险；阶段 0–7 已实施，逐条记录见实施记录第 50 条。 |
| [重构计划.md](重构计划.md) | 13 项重构计划。每项含「笔记原话 → 代码现状 → 要做什么 → 影响面」，末尾附待确认问题清单。动手前先看这份。 |
| [优化计划.md](优化计划.md) | 第二轮定稿方案（审查报告第 2/3 节 + 用户 4 点，共 8 项），已全部落地；动手记录见实施记录「第二轮」。 |
| [优化计划-2.md](优化计划-2.md) | 第三轮方案（用户 5 点）：4 项 UI 调整 + 同步卡顿 / 闪退根因分析；A + B 已落地，E / D / C 待真机验证。动手记录见实施记录「第三轮」。 |
| [背景与卡片毛玻璃方案.md](背景与卡片毛玻璃方案.md) | `beauty` 分支定稿方案：用户自定义 App 背景（仅自选图、不内置默认图、强制深色）、全局卡片毛玻璃（唯一卡片滑块、卡片造型/取色参考 `D:\node\test\ui`）、底栏与侧边栏取色/模糊规则（底栏 blur 24、抽屉 blur 40+saturate 1.5）及双层预模糊架构、释义、范围、实施顺序与真机验收。 |
| [实施记录.md](实施记录.md) | 每个小任务实际改了什么、为什么、验证情况、对应提交（已记录到第 90 条）。 |
| [复盘-回收站缓存回归-2026-12-21.md](复盘-回收站缓存回归-2026-12-21.md) | 回收站入口迁入我的页后因常驻 watch 让 autoDispose provider 失效、软删又不发事件的回归复盘：经过、自省、后续硬规则与待补防线。 |
| [审查报告-2026-12-11.md](审查报告-2026-12-11.md) | 对 11 个功能提交的独立全量审查：5 个需修问题、7 条可选优化、已核对无问题清单、真机点测清单。 |
| [构建说明.md](构建说明.md) | 本机打包的环境基线、4 个已踩坑（link.exe / cmake / --no-pub / 引擎下载）、Rust 缓存为何每次全量、增量构建的完整命令与提速清单。**改完代码要出包先看这份。** |
| [热重载说明.md](热重载说明.md) | 热重载/热重启/重新构建三档影响面对照（启动路径、单例、isolate、Rust/原生）、本机 debug 包与真机用法、和发布包装机循环的分工、工作规范速查。**日常改 Dart/UI 先看这份，出包看构建说明。** |

---

## 二、必须留在原地的文档（挪走会弄坏工具链，不要移动）

这些文件被构建 / 检查 / 发布脚本按固定路径读取，移动或删除会导致脚本失败。

| 文件 | 用途 | 被谁依赖 |
|---|---|---|
| `LICENSE` | AGPL-3.0 许可证全文 | GitHub 识别许可证；法律文本不可删 |
| `CHANGELOG.md` | 版本变更记录（878 行） | `tool/release.dart`、`mobile/fastlane/Fastfile`、`android-release.yml` 三处按路径读取 |
| `AGENTS.md` | 仓库级工程约定（162 行）：架构分层、命令、发布流程 | AI 助手与 IDE 的项目指令入口 |
| `tool/layer_baseline.txt` | 分层依赖基线 | `tool/check_layers.dart` 中硬编码路径 |
| `packages/foundation/mui/assets/fonts/Dosis-OFL.txt` | 字体许可证 | 必须与字体文件同目录 |
| `packages/foundation/flutter_tiptap/third_party.json` | 第三方来源与许可清单 | 构建与许可核查 |
| `packages/feature_base/moodiary_data/drift_schemas/moodiary/*.json` | 数据库 schema 快照（v1–v6） | drift 迁移代码生成，不可手改 |
| `i18n/**/*.json`、`packages/foundation/mui/lib/src/i18n/*.json` | 翻译资源 | slang 代码生成 |
| `mobile/fastlane/metadata/**/*.txt` | 应用商店发布元数据 | fastlane 发布流程 |
| `.github/ISSUE_TEMPLATE/*.md` | GitHub issue 模板（4 个） | GitHub 只识别该路径 |

---

## 三、随包就近的文档（放在各自包目录，便于改包时查阅）

### 约定类（AGENTS.md）

| 文件 | 内容 |
|---|---|
| `mobile/AGENTS.md` | 组合根：依赖注入、启动三阶段、主题与本地化 |
| `packages/core/moodiary_i18n/AGENTS.md` | 翻译约定：i18n / l10n / Localizations 术语区分 |
| `packages/feature/moodiary_assistant/AGENTS.md` | AI 助手：提示词确定性、记忆边界、工具审批 |
| `packages/feature/moodiary_sync/AGENTS.md` | 同步：读取与冲突解决、写入路径纪律 |
| `packages/feature_base/moodiary_data/AGENTS.md` | 数据层三原则、schema 与迁移约定 |

### 说明类（README.md）

| 文件 | 内容 |
|---|---|
| `packages/feature/moodiary_mcp/README.md` | 本地 MCP 服务：开启方式、端点、鉴权、局域网访问 |
| `packages/feature_base/moodiary_editor/README.md` | 编辑器与共享工具栏 |
| `packages/feature_base/moodiary_tools/README.md` | 日记操作与结构化工具 |
| `packages/foundation/flutter_tiptap/README.md` | Tiptap 编辑器：测试夹具与基准测试 |

---

## 四、已删除的文档（2026-12-09）

以下文件属于上游的贡献者与发布流程，对独立仓库无意义，已删除：

- `CLA.md` — 贡献者许可协议，条款绑定上游账号 `ZhuJHua`
- `CONTRIBUTING.md` — 贡献指南，正文指向上游站点 `docs.moodiary.net`
- `.github/workflows/*.yml`（6 个）— 上游发布流水线：Android 草稿发布、iOS TestFlight、Telegram 通知、质量检查

删除后 `tool/release.dart` 仍可运行，但其 `ios-beta` / `ios-submit` 子命令依赖已删除的流水线，不再可用。

如需恢复，从起始提交 `d5b7d8b` 取回即可。

---

## 五、已删除的说明文档

`README.md` / `README.zh.md`（上游项目说明）已删除：其徽章与链接全部指向上游 `ZhuJHua/moodiary`（下载量、star、release、Trendshift、HelloGitHub、QQ 群、Telegram、moodiary.net），在独立仓库中均为死链。删除前已核实：二者仅互相引用，工具链与 pubspec 均不读取 README。

`res/` 目录（social 徽标图、截图、应用商店徽章，共 10 个文件）此前仅被这两个 README 引用，已一并删除。删除前已在全部 git 跟踪文件中核实无任何引用方。
