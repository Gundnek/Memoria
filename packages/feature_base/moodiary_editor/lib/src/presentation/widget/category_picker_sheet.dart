import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';

class CategoryPickerSheet extends ConsumerWidget {
  final String? currentCategoryId;

  /// 批量移动分类时没有「当前分类」：不高亮任何选项，
  /// 且选「无分类」也算一次有效选择（不会被当成「没改」吞掉）。
  final bool highlightCurrent;

  /// 覆盖默认标题 / 副标题，批量移动时用「移动到分类」而不是「选择分类」。
  final String? title;
  final String? subtitle;

  const CategoryPickerSheet({
    super.key,
    required this.currentCategoryId,
    this.highlightCurrent = true,
    this.title,
    this.subtitle,
  });

  Future<Category?> _create(
    BuildContext context,
    WidgetRef ref,
    String query,
  ) async {
    final draft = await showCategoryEditor(
      context,
      initialName: query,
      initialColor: null,
    );
    if (draft == null || !context.mounted) return null;
    final category = Category.create(
      categoryName: draft.name,
      color: draft.color,
    );
    final saved = await ref
        .read(categoryControllerProvider.notifier)
        .upsertCategory(category);
    if (!saved) toast.error(message: l10n.diary.categoryCreateFailed);
    return saved ? category : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = this.title ?? context.l10n.editor.pickCategory;
    final subtitle =
        this.subtitle ?? context.l10n.editor.categoryPickerSubtitle;
    final async = ref.watch(orderedCategoriesProvider);
    if (!async.hasValue) {
      // 加载态没有新建入口；关闭靠点面板外遮罩。
      return MSheetScaffold<List<Category?>>(
        title: title,
        icon: LucideIcons.folder,
        child: async.buildLoading(data: (_) => const SizedBox.shrink()),
      );
    }
    return async.buildLoading(
      data: (categories) {
        final options = <MSheetOption<Category?>>[];
        Category? selected;
        for (final category in <Category?>[null, ...categories]) {
          if (highlightCurrent && category?.id == currentCategoryId) {
            selected = category;
          }
          options.add(
            MSheetOption(
              value: category,
              label: category?.categoryName ?? context.l10n.editor.noCategory,
              leading: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: .circle,
                  color: category == null
                      ? null
                      : categoryColorOf(
                          id: category.id,
                          colorValue: category.color,
                        ),
                  border: category == null
                      ? Border.all(
                          color: context.theme.colors.outline,
                          width: 1.4,
                        )
                      : null,
                ),
              ),
            ),
          );
        }
        return MetaPickerSheet<Category?>.single(
          chipSize: .medium,
          title: title,
          subtitle: subtitle,
          icon: LucideIcons.folder,
          searchHint: context.l10n.diary.categorySearchHint,
          matchesLabel: (count) =>
              context.l10n.editor.pickerMatches(count: count),
          onCreate: (query) => _create(context, ref, query),
          options: options,
          selected: selected,
          highlightSelected: highlightCurrent,
        );
      },
    );
  }

  static Future<(bool, Category?)> show({
    required BuildContext context,
    required String? currentCategoryId,
    bool highlightCurrent = true,
    String? title,
    String? subtitle,
  }) async {
    final result = await MSheet.show<List<Category?>>(
      context,
      builder: (_) => CategoryPickerSheet(
        currentCategoryId: currentCategoryId,
        highlightCurrent: highlightCurrent,
        title: title,
        subtitle: subtitle,
      ),
    );
    if (result == null) return (false, null);
    final category = result.single;
    // 批量移动没有「当前分类」可比：只要面板返回了值就算选中，
    // 包括「无分类」（category 为 null）。
    if (!highlightCurrent) return (true, category);
    return category?.id == currentCategoryId ? (false, null) : (true, category);
  }
}
