// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tiptap/flutter_tiptap.dart' as ft;
import 'package:moodiary_editor/moodiary_editor.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_ml/moodiary_ml.dart';
import 'package:moodiary_platform/moodiary_platform.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_storage/testing.dart';
import 'package:mui/mui.dart';

import 'support/settle.dart';

final _schema = ft.Schema.standard();

String _document() => jsonEncode(
  _schema
      .node(
        'doc',
        attrs: {'v': 2},
        content: [
          _schema.node('audio', attrs: {'src': 'audio-1.m4a', 'name': 'Voice'}),
          _schema.node('paragraph'),
        ],
      )
      .toJson(),
);

class _FakeSpeechTranscriber implements SpeechTranscriber {
  _FakeSpeechTranscriber(this.result);

  final SpeechTranscriptionResult result;
  final calls = <String>[];
  Completer<SpeechTranscriptionResult>? pending;

  @override
  Future<SpeechTranscriptionResult> transcribeFile(
    String path, {
    int? maxChars,
    bool force = false,
  }) {
    calls.add(path);
    return pending?.future ?? Future.value(result);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('selecting audio shows transcribe and inserts its text', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('moodiary-editor-speech-');
    addTearDown(() => root.deleteSync(recursive: true));
    PlatformService.get()
      ..applicationSupportPath = root.path
      ..applicationCachePath = '${root.path}/cache';
    KVStore.installForTesting(MemoryKVStorage());
    addTearDown(KVStore.resetForTesting);
    final pending = Completer<SpeechTranscriptionResult>();
    final transcriber = _FakeSpeechTranscriber(
      const SpeechTranscriptionResult.transcribed('未完成'),
    )..pending = pending;
    final controller = MoodiaryEditorController();
    addTearDown(controller.panel.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [speechTranscriberProvider.overrideWithValue(transcriber)],
        child: TranslationProvider(
          child: MaterialApp(
            theme: buildMuiTheme(brightness: .light),
            localizationsDelegates: const [
              ...GlobalMaterialLocalizations.delegates,
              GlobalMuiLocalizations.delegate,
            ],
            builder: (context, child) =>
                MaterialUiCompatibilityBridge(child: child!),
            home: Scaffold(
              body: MoodiaryEditorView(
                controller: controller,
                initialContent: _document(),
              ),
            ),
          ),
        ),
      ),
    );
    await settleEditor(tester);

    await tester.tap(find.text('Voice'));
    await settleEditor(tester);
    expect(controller.state.value.nodeType, EditorNodeType.audio);
    expect(find.text(l10n.editor.toolbar.transcribe), findsOneWidget);

    await tester.tap(find.text(l10n.editor.toolbar.transcribe));
    await tester.pump();
    expect(transcriber.calls, hasLength(1));
    expect(transcriber.calls.single, endsWith('audio-1.m4a'));
    expect(find.text(l10n.editor.toolbar.transcribing), findsOneWidget);

    pending.complete(const SpeechTranscriptionResult.transcribed('这是转写结果'));
    await settleEditor(tester);
    final editor = tester.widget<ft.TiptapEditor>(find.byType(ft.TiptapEditor));
    expect(editor.controller.state.doc.child(0).type, 'audio');
    expect(editor.controller.state.doc.child(1).textContent, '这是转写结果');
    expect(find.text(l10n.editor.toolbar.transcribing), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
