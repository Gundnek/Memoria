# 上游 Bug 修复报告

> 整理自本地仓库全部 120 个提交（基线 `d5b7d8b` → `2450fa7`，2026-12-09 ~ 2026-12-21），共筛出 39 个 `fix` / `revert` 类提交。本文只保留**在上游基线代码中即可复现、不依赖本地新增功能**的问题，共 10 项，按建议修复优先级排列。
> 条目中的「提交」是本地修复提交哈希，仅用于对照本地 diff；文件路径以仓库根为基准，修复后版本可直接参考本地对应文件。

## 总览

| # | 优先级 | 模块 | 现象 | 本地修复提交 |
|---|---|---|---|---|
| 1 | P0 | 视频（播放器端口 / 编辑器 / 全屏） | 竖屏 MP4 在部分 Android 机型上画面横躺、卡片被拉宽或压扁；180° 视频在旧系统上倒置 | `425fa57` `f83609b` `237ee0c` `23f4dcf` `db789c2` |
| 2 | P1 | MCP | 局域网鉴权失败 5 次锁定 15 分钟，锁定期间**正确 token 也被 429 拒绝** | `c85255e` |
| 3 | P1 | 列表数据层 | 批量删除后列表整页重载只拉第一页，长列表滚动被甩回顶部 | `1fd061a` |
| 4 | P1 | Markdown 导入 | Android 选择器只显示 zip、选不到单个 `.md` 文件 | `d5d194a` |
| 5 | P1 | 存储管理 | 「文件」分类显示有占用但点进去空列表；「AI 模型」跳到语义检索页看不到模型占用 | `fd0133c` |
| 6 | P2 | 分类 / 地点管理 | 进入页面先闪一下「暂无日记」，计数到位后才变成数字 | `41ab423` |
| 7 | P2 | 搜索页 | 搜索历史内容少时垂直居中、沉在屏幕中部 | `85e56ad` |
| 8 | P2 | UI 主题 | 手势导航设备（HyperOS）`padding.bottom=0` 时，多页最后一块内容贴死屏幕底边 | `91fb495` |
| 9 | P2 | 开发脚本 `tool/task.dart` | Windows 下受影响包检测匹配不到路径 | `3d09e25` |
| 10 | P3（UX 建议） | 侧边栏 | 从侧边栏进管理面板，返回后侧边栏保持收起 | `0655bd8` |

---

## 1. [P0] 竖屏视频画面横躺 / 被拉成横屏 / 被压扁

### 现象

- 编辑页插入或打开含竖屏视频的笔记：视频卡片变成 16:9 扁卡，画面被横向拉伸；或者画面本身横躺 90°。
- 横屏编码 + 旋转元数据 90° 的普通手机竖拍视频（如 1280×720 + rotate 90）在 Android 17 小米机型复现。
- 竖拍编码（无旋转元数据）的视频表现为画面正立但被压进 16:9 卡片（「压扁」），与上一种共用同一根因——**尺寸和旋转角一个都没拿到**。
- 另在 Android 10 以下 / 华为 Android 10（SurfaceTexture 分支）上，180° 视频会被转两次、上下颠倒；文件头 `tkhd` 长度写坏会越界误读旋转角；`stsd` 宽高写 0×0 或缺失时整条宽高比读取失败，退回 16:9。

### 根因

1. `video_player_android` 1.9.2 的 `TextureExoPlayerEventListener.sendInitialized()` 只在播放器 `STATE_READY` 时读一次 `exoPlayer.videoSize`。解码器的输出格式（`rotation-degrees`）通常晚约 10ms 才就绪，就绪瞬间 `videoSize` 为 0，插件上报 `0×0` 且旋转角为 0，之后再不上报。
2. Flutter 侧认可了这次 `0×0`：编辑器 `playback.dart` / `nodes.dart` 拿不到有效宽高比时回落 16:9；全屏页只靠封面图播种；旋转角为 0，`VideoPlayer` 不转画面；Android 10+ 的引擎纹理停在编码朝向，必须由 Flutter 补 `RotatedBox`。
3. SurfaceTexture 分支 `handlesCropAndRotation() == true`：纹理已由平台转正，但插件报的是**编码宽高 + 旋转 0**。旧逻辑「插件报出有效尺寸就以插件为准」会把竖屏宽高比算反，排成横屏卡片。
4. 「平台已转正」分支旧实现只清 90°/270° 的旋转，180° 会被再转一次。

### 涉及文件（上游基线均存在）

- `mobile/lib/app/media/video_player_port_impl.dart`（`VideoPlayerPluginPort`：`initialize` / `snapshot` / `buildSurface`）
- `packages/feature_base/moodiary_editor/lib/src/editor/playback.dart`、`host.dart`、`nodes.dart`、`commands.dart`
- `packages/feature_base/moodiary_components/lib/src/common/video/video_fullscreen_page.dart`（`showByName` 初始宽高比）
- `packages/foundation/mui/lib/src/components/common/video/video_playback_controller.dart`（`seedAspect`）

### 修复方案

新增 `packages/foundation/moodiary_utils/lib/src/video_header.dart`，在 Dart 侧直接读 ISO BMFF（MP4/MOV）文件头，不再依赖插件竞态上报：

- `readVideoHeader(path)`：解析第一条视频轨道的 `stsd` 编码宽高与 `tkhd` 矩阵顺时针旋转角（0/90/180/270）；`stsd` 为 0×0 或缺失时退回 `tkhd` 里的 16.16 显示尺寸换回编码朝向；非 MP4/MOV、损坏文件返回 null。
- 播放器端口：`snapshot` 的宽高、旋转角一律以文件头为准，插件值只作兜底；`buildSurface` 按「文件头旋转角减去 `VideoPlayer` 内部已应用的 rotationCorrection」决定是否再补 `RotatedBox`；平台已转正分支清掉包括 180° 在内的全部旋转角。
- 编辑器：`seedAspect` 让播放器在插件报出有效值前先用封面宽高比占位；`_videoCardSize` 按视频自身比例算卡片（竖屏铺满行、宽版面限高 480 且居中、比例小于 1:3 按 1:3 兜底）；插入视频前 `prepareVideoAspect` 先读文件头，避免先按 16:9 再跳。
- 全屏页初始宽高比改为「文件头优先、封面兜底」。
- `tkhd` 读取做边界检查，任何异常返回 null。

### 验证

本地新增 `video_header_test.dart`（21 条全过）、`video_playback_machine_test.dart`（23 条全过）、宿主工程端口用例（20 条全过，模拟插件上报 0×0 与快速就绪丢旋转角两种情况）、`video_cover_aspect_test.dart`；真机重新打包后用户确认修复（竖屏按自身比例显示、不再压扁）。`moodiary_editor` / `mobile` 包测试受本机 native hook 限制未能运行，属未本地复核项。

---

## 2. [P1] MCP 局域网鉴权失败锁定：锁定期间正确 token 也被 429 拒绝

### 现象

同一局域网 IP 连续 5 次携带错误 Bearer token，`McpHttpEndpoint` 返回 429 + `Retry-After`，锁定 15 分钟。锁定判定发生在 token 校验**之前**，因此：

- 一旦被锁，该 IP 随后携带**正确 token** 依旧拿到 429，必须等 15 分钟解锁；
- 客户端 token 轮换 / 用户重新复制 token 期间旧 token 失败几次就会把自己锁死。

### 根因

`packages/feature/moodiary_mcp/lib/src/transport/mcp_http_endpoint.dart` 中 `_checkAuth` 先查 `_authFailures[ip].blockedUntil` 再调 `hasValidBearerToken`；`_maxAuthFailures = 5`、`_lockoutDuration = 15min`，失败计数按非回环 IP 累计。

### 建议

二选一（本地按用户要求选了 A）：

- **A. 移除局域网失败锁定**：`_checkAuth` 只做 `hasValidBearerToken`，失败统一 401（本地 `c85255e` 即此方案，新增 `repeated auth failures never lock out the client`，26 次错误 token 后仍 401、正确 token 可通过，覆盖 `allowLan` false/true）。
- **B. 保留限流但修顺序**：先校验 token，正确则直接放行并清计数；只对错误 token 计数，锁定仅在连续错误达到阈值后生效，且允许正确 token 解除锁定。

---

## 3. [P1] LoadMore 整页重载只拉第一页，批量删除后滚动被甩回顶部

### 现象

列表已翻到很深的位置（例如加载了几百条），执行批量删除后触发整页刷新，列表只剩 `pageSize` 条，当前滚动偏移越界，滚动物理把视图甩回顶部，用户需要重新翻页。

### 根因

`packages/feature_base/moodiary_data/lib/src/loadmore.dart` 的 `LoadMoreMixin` 整页重载分支（`refresh == true` 或事件触发全量重拉）固定 `load(limit: pageSize, offset: 0)`，把「已加载的 N 页」裁回 1 页。

### 修复

```dart
final limit = previous == null
    ? pageSize
    : math.max(pageSize, previous.items.length);
while (active()) {
  _missedEvent = false;
  final rows = await load(limit: limit, offset: 0);
  ...
  hasMore: items.length >= limit,
```

即整页重载沿用重载前的已加载深度，只重拉相同数量；`hasMore` 的判定阈值同步改为 `limit`。本地新增回归用例 `packages/feature/moodiary_diary/test/batch_delete_scroll_test.dart`。

---

## 4. [P1] Android Markdown 导入选择器看不到单个 `.md` 文件

### 现象

导入 Markdown 时点击「选择文件」，系统文件选择器里只列得出 `.zip`，单个 `.md` 文件灰掉/不显示，无法导入单篇。

### 根因

`packages/feature/moodiary_export/lib/src/presentation/markdown_import_page.dart` 的 `_pickFile()` 调用：

```dart
pickFile(allowedExtensions: ['zip', 'md'])
```

`file_picker` 在 Android 上把自定义扩展名经 `MimeTypeMap.getMimeTypeFromExtension` 转成 MIME 放进 `EXTRA_MIME_TYPES`；`.md` 没有稳定 MIME（系统表可能无映射，文件提供方也常报 `text/plain` / `application/octet-stream`），过滤后只剩 zip 可见。

### 修复

- Android 不传 `allowedExtensions`（放开选择器），选完后在应用内按扩展名校验：`.md` / `.markdown` / `.zip`（忽略大小写），不支持时 toast `export.importUnsupportedFile` 并保留之前已选文件；
- 非 Android 平台仍传 `['zip', 'md', 'markdown']` 收窄过滤；
- 校验方法落在 `MarkdownImportSource.supports(path)`（`import_source.dart`），并有 `import_source_test.dart` 覆盖大小写、目录路径、非支持扩展名。

---

## 5. [P1] 存储管理「文件」「AI 模型」分类跳转与统计口径不一致

### 现象

- 「文件」分类显示有占用，点进去是附件库的「文件」tab，里面却是空的（或远少于统计值）；
- 「AI 模型」分类点进去直接跳「设置 → AI → 语义检索」，看不到语音模型、旧版模型、未完成下载文件等实际磁盘占用。

### 根因

`mobile/lib/app/settings/storage/storage_page.dart` 的分类路由写死：

```dart
0 => const SemanticSearchRoute(),        // AI 模型
6 => const MediaRoute(type: 'file'),     // 文件
```

- 存储总览扫描的是磁盘上整个 `file/` 目录（含回收站日记的附件、未被任何日记引用的孤儿文件），而附件库只列「未进回收站的日记」的附件，两者口径不一致就会出现「有占用但列表为空」；
- 模型目录 `model/` 同时包含嵌入模型、语音模型、旧版模型和 `.part` 下载中文件，语义检索页只覆盖其中一部分。

### 建议

本地 `fd0133c` 的做法：

- 新增 `scanStorageArea(area)`（`packages/core/moodiary_files/lib/src/storage_scanner.dart`），在 isolate 中按与总览相同的遍历/归类规则列出单区每个文件的路径、字节数、修改时间与清理归类；
- 新增通用的明细页 `StorageDetailPage`（`mobile/lib/app/settings/storage/storage_detail_page.dart`）与两条路由 `/setting/storage/models`、`/setting/storage/files`，不再跳转语义检索 / 附件库；
- 文件页对能匹配附件库的记录显示友好名，否则标「未被日记引用」；模型页顶部给「语义检索」「语音转写」入口，下方列出实际模型文件与占用。

---

## 6. [P2] 分类 / 地点管理页计数未就绪时闪「暂无日记」

### 现象

进入分类管理或地点管理页，先闪一下每项「暂无日记」，随后数字才跳出来。

### 根因（基线代码）

```dart
// category_manager_page.dart
final counts = ref.watch(categoryDiaryCountsProvider).value?.byCategory
    ?? const <String, int>{};
// 随后 _buildList(filtered, counts) 里 counts[id] ?? 0 被当成 0 条
```

`categoryDiaryCountsProvider` / `placeFootprintsProvider` 是异步 provider，首次进入时 `AsyncLoading.value == null`，被 `?? {}` 当成空计数，于是渲染出 0 条占位文案；计数返回后才刷新为真实数字。

### 修复

- 两个页面：计数仍为 `null` 且非 `hasError` 时整页返回 `MLoading()`（与标签管理页一致），出错时才回退原行为避免永久转圈；
- `categoryDiaryCountsProvider`、`placeFootprintsProvider` 改 `@Riverpod(keepAlive: true)`：抽屉/地图页算过之后进管理页直接命中缓存（二者本来就有日记事件防抖失效，不会读旧计数）。

---

## 7. [P2] 搜索历史垂直居中

### 现象

搜索页刚进入或结果很少时，搜索历史内容不是贴顶排列，而是沉在屏幕中部。

### 根因

`packages/feature/moodiary_diary/lib/src/presentation/search/search_page.dart` 的 `AnimatedSwitcher` 使用默认 `layoutBuilder`：

```dart
child: AnimatedSwitcher(
  duration: Durations.short3,
  child: _buildBody(context, state),
),
```

`AnimatedSwitcher` 默认 `Stack(alignment: Alignment.center)`，子项内容不足一屏时被垂直居中。

### 修复

```dart
layoutBuilder: (current, previous) => Stack(
  fit: StackFit.expand,
  children: [...previous, ?current],
),
```

让子项撑满可用高度，搜索历史自然贴顶。

---

## 8. [P2] `safeBottom` 在手势导航设备为 0，底部内容贴死屏幕底边

### 现象

HyperOS 等手势导航设备把 `MediaQuery.padding.bottom` 上报为 0，设置页、视图模式页等多页最后一块内容贴死屏幕底边，差几像素被切；日记管理列表、编辑器迁移落地页原本零底部留白。

### 根因

`packages/foundation/mui/lib/src/themes/theme.dart`：

```dart
double get safeBottom => MediaQuery.paddingOf(this).bottom;
```

### 修复

```dart
const _kMinSafeBottom = 16.0;

double get safeBottom =>
    math.max(MediaQuery.paddingOf(this).bottom, _kMinSafeBottom);
```

统一在 `safeBottom` 一处加 16 下限；另为 `packages/feature/moodiary_diary/lib/src/presentation/manager/diary_manager_page.dart` 的 `ListView` 与 `packages/feature_base/moodiary_migration/lib/src/editor_migration_page.dart` 底部补 `context.safeBottom` 内边距。

---

## 9. [P2] `tool/task.dart` 在 Windows 下受影响包检测失效

### 现象

Windows 上开发执行受影响包检测时，git 变更文件与 melos 包目录前缀对不上，检测不到被改动的 package。

### 根因

`tool/task.dart` 的 `_packageDirs()` 用 `Directory.current.path` 与 `melos list --json` 的 `location` 做 `substring(root.length + 1)`。Windows 上 `melos` 输出反斜杠路径，`git diff --name-only` 输出正斜杠，后续前缀匹配失败。

### 修复

```dart
final root = Directory.current.path.replaceAll(r'\', '/');
...
p['name'] as String: (p['location'] as String)
    .replaceAll(r'\', '/')
    .substring(root.length + 1),
```

统一成正斜杠再截取/匹配（`3d09e25`）。改动已加 `Changelog: skip`。

---

## 10. [P3 / UX 建议] 从侧边栏进入管理面板，返回后侧边栏未恢复展开

### 现象

侧边栏展开 → 进入分类/标签管理页（侧边栏会先收起）→ 纯返回首页后，侧边栏保持收起；用户需要再点一次菜单按钮。而点击管理页里的条目跳转首页筛选时，侧边栏应保持收起（这是跳转不是返回）。

### 根因

`packages/feature/moodiary_diary/lib/src/presentation/widget/category_drawer.dart` 的 `_open()`：

```dart
void _open(MoodiaryRouteBase route) {
  Navigator.of(context).pop();
  route.push(context);
}
```

没有等待路由返回，也不区分「返回」与「点条目跳走」。管理页点击条目用 `popUntil(route.isFirst)` 回首页并挂筛选。

### 本地修复思路（`0655bd8`）

- `_open` 改 `async`：先抓 `Scaffold.of(context)`，`await route.push<bool>(context)` 等结果；返回 `true` 表示「跳走」不恢复，否则 `scaffold.openDrawer()` 恢复展开；
- 管理页点击条目改走 `popHomeFromManagerPanel(context)`，用 `popUntilWithResult<bool>((r) => r.isFirst, true)` 把结果带回。

---

## 附录 A：其余修复类提交（本地新增功能缺陷或 UI/设计偏好，不建议作为上游 bug 提交）

| 分类 | 提交 | 说明 |
|---|---|---|
| 本地新增功能 bug | `dadcef1` | 本地卡片字段开关 KV 监听 / 标签字段 / 多选图片导出 OOM 与分享 / 全选空列表 |
| 本地新增功能 bug | `7ca5dc0` | 本地新增日期滚轮组件只约束日期、保留秒、五列排版 |
| 本地新增功能 bug | `5481ab8` | 本地卡片标签字段兜底与全选加载异常 |
| 本地新增功能 bug | `9dd8551` | 本地多选「取消全选」只清空选中集不退出多选模式 |
| 本地新增功能 bug | `0b05e98` | 补生成本地改名后的 generated 文件 `MoodInsightsData` |
| 本地新增功能 bug | `911586e` | 本地 AI 助手笔记选择器分页位移、引用卡片缓存、提示词单复数 |
| 本地新增功能 bug | `47285cd` | 本地新增 `web_search` 工具的摘要误报 + Bing RSS 兜底 |
| 本地新增功能 bug | `b470be9` | 本地 AI 会话预加载的占位与首帧闪烁 |
| 本地新增功能 bug | `e4a913e` `6ba8d7d` `7d0bcc8` | 本地新增语音常驻 worker 响应端口 / 握手超时 / 编辑器音频工具栏 |
| 本地 revert | `729a8f9` | 回滚本地地图/我的页功能注释 |
| UI / 设计偏好 | `82f971f` `fa80eef` `51ece65` `6ef8a48` `0bf0dd6` `d154a39` `cc06390` | 首页信息流卡片间距、行数、媒体网格样式 |
| UI / 设计偏好 | `c3dce66` | 撤销本地「四筛选一行」恢复横向滑动 |
| UI / 设计偏好 | `b6502d7` `1e0abfd` | 图片 / 视频插入默认宽度改 75% |
| UI / 设计偏好 | `e824d16` `eab90cb` `1297dd4` | 设置页图标与外观组顺序调整 |

## 附录 B：统计与说明

- 基线：`d5b7d8b chore: initial commit of local snapshot`（2026-12-09）。本文所称「上游代码」指基线中已存在的文件与逻辑。
- 全部本地提交 120 个；`fix` / `revert` 类提交 39 个。其中 14 个涉及上游已有代码，收敛为本文 10 项问题（视频 5 个提交合并为第 1 项；部分提交同时包含本地新功能改动，只摘取上游相关部分）。
- 本机受 MSVC / native hook 限制，多数 `flutter test` 无法运行；各条目验证情况已分别写明。视频问题已在真机打包验证，其余条目有单元测试的已列出对应测试文件，未跑部分建议上游在 CI 环境复核。
