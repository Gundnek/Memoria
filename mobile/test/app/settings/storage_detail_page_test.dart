// ignore_for_file: deprecated_member_use

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_mobile/app/settings/storage/storage_detail_page.dart';
import 'package:mui/mui.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    StorageArea area,
    StorageAreaDetail detail,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storageAreaDetailProvider.overrideWith((ref, _) async => detail),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildMuiTheme(brightness: .light),
            locale: const Locale('zh'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: const [
              ...GlobalMaterialLocalizations.delegates,
              GlobalMuiLocalizations.delegate,
            ],
            builder: (context, child) => MaterialUiCompatibilityBridge(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
            ),
            home: StorageDetailPage(area: area),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'model detail lists model files in sections, not the semantic page',
    (tester) async {
      await show(
        tester,
        StorageArea.model,
        StorageAreaDetail(
          listing: StorageAreaListing(
            area: StorageArea.model,
            files: [
              const StorageAreaFile(
                path: '/support/model/qwen3-embedding-0.6b-int8.onnx',
                name: 'qwen3-embedding-0.6b-int8.onnx',
                bytes: 1024,
              ),
              const StorageAreaFile(
                path: '/support/model/unknown.bin',
                name: 'unknown.bin',
                bytes: 512,
                kind: StorageCleanupKind.unusedModel,
              ),
            ],
          ),
        ),
      );
      expect(find.text('AI 模型'), findsOneWidget);
      expect(find.text('模型管理'), findsOneWidget);
      expect(find.text('占用明细'), findsOneWidget);
      expect(find.text('语义检索'), findsOneWidget);
      expect(find.text('语音转写'), findsOneWidget);
      expect(find.text('qwen3-embedding-0.6b-int8.onnx'), findsOneWidget);
      expect(
        find.text('嵌入模型 · Qwen3-Embedding 0.6B · 1.00 KB'),
        findsOneWidget,
      );
      expect(find.text('unknown.bin'), findsOneWidget);
      expect(find.text('不再使用的模型 · 512 B'), findsOneWidget);
      expect(find.text('2 个文件'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'file detail lists every stored file and marks unreferenced ones',
    (tester) async {
      await show(
        tester,
        StorageArea.file,
        StorageAreaDetail(
          listing: StorageAreaListing(
            area: StorageArea.file,
            files: [
              const StorageAreaFile(
                path: '/support/file/file-1.pdf',
                name: 'file-1.pdf',
                bytes: 1536,
              ),
              const StorageAreaFile(
                path: '/support/file/file-2.txt',
                name: 'file-2.txt',
                bytes: 10,
                kind: StorageCleanupKind.unusedMedia,
              ),
            ],
          ),
          displayNames: const {'file-1.pdf': '计划.pdf'},
        ),
      );
      expect(find.text('文件'), findsOneWidget);
      expect(find.text('占用明细'), findsOneWidget);
      expect(find.text('计划.pdf'), findsOneWidget);
      expect(find.text('PDF · 1.50 KB'), findsOneWidget);
      expect(find.text('file-2.txt'), findsOneWidget);
      expect(find.text('TXT · 10 B · 未被日记引用'), findsOneWidget);
      expect(find.text('2 个文件'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
