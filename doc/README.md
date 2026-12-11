# 项目文档索引

本仓库是 moodiary 的独立副本，与上游 `ZhuJHua/moodiary` 无关联，不同步上游更新。

本文件是全部文档的入口。文档按用途分三类：**本目录的**、**必须留在原地的**、**随包就近的**。

---

## 一、`doc/` 目录（可自由增删）

| 文件 | 内容 |
|---|---|
| [重构计划.md](重构计划.md) | 13 项重构计划。每项含「笔记原话 → 代码现状 → 要做什么 → 影响面」，末尾附待确认问题清单。动手前先看这份。 |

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
| `packages/feature_base/moodiary_data/drift_schemas/moodiary/*.json` | 数据库 schema 快照（v1–v4） | drift 迁移代码生成，不可手改 |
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
