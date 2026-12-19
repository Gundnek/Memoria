import 'dart:io';

import 'package:drift/drift.dart';
import 'package:moodiary_files/moodiary_files.dart';
import 'package:moodiary_logging/moodiary_logging.dart';
import 'package:moodiary_ml/moodiary_ml.dart';

import 'db/database.dart';
import 'db/db_codec.dart';

/// Local derivation storage for audio files: recording metadata and cached
/// transcripts keyed by physical file name. Never exported or synced.
class AudioRepository {
  AudioRepository(this._db);

  final MoodiaryDatabase _db;

  static const String statusReady = 'ready';
  static const String statusFailed = 'failed';

  Future<AudioMetaRow?> metaOf(String fileName) => (_db.select(
    _db.audioMeta,
  )..where((t) => t.fileName.equals(fileName))).getSingleOrNull();

  Future<void> rememberMeta({
    required String fileName,
    Duration? duration,
    int? durationMs,
    int? sizeBytes,
    DateTime? updatedAt,
  }) async {
    final existing = await metaOf(fileName);
    await _db
        .into(_db.audioMeta)
        .insertOnConflictUpdate(
          AudioMetaCompanion.insert(
            fileName: fileName,
            durationMs: Value(
              durationMs ?? duration?.inMilliseconds ?? existing?.durationMs,
            ),
            sizeBytes: Value(sizeBytes ?? existing?.sizeBytes),
            updatedAt: dbTime(updatedAt ?? DateTime.timestamp()),
          ),
        );
  }

  /// Adds `audio_meta` rows for audio files present on disk that have no row
  /// yet. Existing rows are left untouched; files are probed sequentially in
  /// the background.
  Future<int> backfillMissingMeta() async {
    final dir = Directory(AppFiles.getRealPath('audio', ''));
    final List<FileSystemEntity> entries;
    try {
      if (!await dir.exists()) return 0;
      entries = await dir.list(followLinks: false).toList();
    } catch (e, s) {
      logger.e('audio meta backfill scan failed', error: e, stackTrace: s);
      return 0;
    }
    final known = {
      for (final row in await _db.select(_db.audioMeta).get()) row.fileName,
    };
    var added = 0;
    for (final entry in entries) {
      if (entry is! File) continue;
      final name = entry.path.split(Platform.pathSeparator).last;
      if (known.contains(name)) continue;
      int? size;
      try {
        size = await entry.length();
      } catch (_) {}
      Duration? duration;
      try {
        duration = await probeAudioDuration(entry.path);
      } catch (_) {}
      try {
        await rememberMeta(fileName: name, duration: duration, sizeBytes: size);
        added++;
      } catch (e, s) {
        logger.e(
          'audio meta backfill write failed for $name',
          error: e,
          stackTrace: s,
        );
      }
    }
    return added;
  }

  Future<AudioTranscriptRow?> transcriptOf(String fileName) => (_db.select(
    _db.audioTranscripts,
  )..where((t) => t.fileName.equals(fileName))).getSingleOrNull();

  Future<void> saveTranscriptReady({
    required String fileName,
    required String modelId,
    required String text,
    required String language,
    DateTime? updatedAt,
  }) async {
    await _db
        .into(_db.audioTranscripts)
        .insertOnConflictUpdate(
          AudioTranscriptsCompanion.insert(
            fileName: fileName,
            status: statusReady,
            text$: Value(text),
            language: Value(language),
            modelId: Value(modelId),
            error: const Value(null),
            updatedAt: dbTime(updatedAt ?? DateTime.timestamp()),
          ),
        );
  }

  Future<void> saveTranscriptFailed({
    required String fileName,
    required String modelId,
    required String error,
    DateTime? updatedAt,
  }) async {
    await _db
        .into(_db.audioTranscripts)
        .insertOnConflictUpdate(
          AudioTranscriptsCompanion.insert(
            fileName: fileName,
            status: statusFailed,
            modelId: Value(modelId),
            error: Value(error),
            updatedAt: dbTime(updatedAt ?? DateTime.timestamp()),
          ),
        );
  }

  /// Removes both derived rows for the given audio files (hard delete).
  Future<void> deleteFiles(Iterable<String> fileNames) async {
    final names = fileNames.toSet().toList();
    if (names.isEmpty) return;
    await _db.transaction(() async {
      await (_db.delete(
        _db.audioMeta,
      )..where((t) => t.fileName.isIn(names))).go();
      await (_db.delete(
        _db.audioTranscripts,
      )..where((t) => t.fileName.isIn(names))).go();
    });
  }
}

/// Adapts [AudioRepository] to the `moodiary_ml` transcript store port.
class AudioTranscriptStore implements SpeechTranscriptStore {
  AudioTranscriptStore(this._repository);

  final AudioRepository _repository;

  static String fileNameOf(String audioPath) {
    final slash = audioPath.lastIndexOf('/');
    final backslash = audioPath.lastIndexOf(r'\');
    final sep = slash > backslash ? slash : backslash;
    return audioPath.substring(sep + 1);
  }

  @override
  Future<SpeechTranscriptCache?> readReady({
    required String audioPath,
    required String modelId,
  }) async {
    final row = await _repository.transcriptOf(fileNameOf(audioPath));
    if (row == null ||
        row.status != AudioRepository.statusReady ||
        row.modelId != modelId) {
      return null;
    }
    final text = row.text$;
    if (text == null) return null;
    return SpeechTranscriptCache(text: text, language: row.language ?? '');
  }

  @override
  Future<void> writeReady({
    required String audioPath,
    required String modelId,
    required String text,
    required String language,
  }) => _repository.saveTranscriptReady(
    fileName: fileNameOf(audioPath),
    modelId: modelId,
    text: text,
    language: language,
  );

  @override
  Future<void> writeFailed({
    required String audioPath,
    required String modelId,
    required String error,
  }) => _repository.saveTranscriptFailed(
    fileName: fileNameOf(audioPath),
    modelId: modelId,
    error: error,
  );
}
