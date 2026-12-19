// Migration-test view of schema v6: the frozen v5 snapshot plus the audio
// tables introduced in v6, reusing the current generated table definitions
// (their SQL is byte-identical to the v6 snapshot). Kept in sync with
// `drift_schema_v6.json`; `drift_dev make-migrations` can replace this file
// with a full generated snapshot when run in an environment with a native
// sqlite3 build.
import 'package:drift/drift.dart';
import 'package:moodiary_data/moodiary_data.dart' as current;

import 'schema_v5.dart';

class DatabaseAtV6 extends DatabaseAtV5 {
  DatabaseAtV6(super.e);

  late final current.AudioMeta audioMeta = current.AudioMeta(this);
  late final current.AudioTranscripts audioTranscripts =
      current.AudioTranscripts(this);
  late final Index idxAudioTranscriptsStatus = Index(
    'idx_audio_transcripts_status',
    'CREATE INDEX idx_audio_transcripts_status ON audio_transcripts (status)',
  );

  @override
  int get schemaVersion => 6;

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    ...super.allSchemaEntities,
    audioMeta,
    audioTranscripts,
    idxAudioTranscriptsStatus,
  ];
}
