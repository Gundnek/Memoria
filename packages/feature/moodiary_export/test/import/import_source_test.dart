import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_export/moodiary_export.dart';

void main() {
  group('MarkdownImportSource.supports', () {
    test('accepts single markdown files and zip archives', () {
      for (final name in [
        '2026-09-06-晴天.md',
        'notes.MD',
        'readme.markdown',
        '日记.zip',
        'archive.ZIP',
        '/cache/file_picker/uuid/日记.md',
      ]) {
        expect(MarkdownImportSource.supports(name), isTrue, reason: name);
      }
    });

    test('rejects anything else', () {
      for (final name in [
        'note.txt',
        'note.md.bak',
        'md',
        'archive.rar',
        'archive.7z',
        'archive.zip.md.txt',
        '',
      ]) {
        expect(MarkdownImportSource.supports(name), isFalse, reason: name);
      }
    });
  });
}
