import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/settings/presentation/widget/ai_model_tiles.dart';

/// 语义检索页：嵌入模型选择 / 重建索引 / 模型下载源。
class SemanticSearchPage extends ConsumerWidget {
  const SemanticSearchPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.semanticTitle)),
      body: Padding(
        padding: const .symmetric(horizontal: 8.0),
        child: CustomScrollView(
          slivers: [
            MSliverSettingGroup(
              children: [
                ...buildSemanticTiles(context, ref),
                const ModelDownloadTile(),
              ],
            ),
            SliverGap(context.safeBottom),
          ],
        ),
      ),
    );
  }
}
