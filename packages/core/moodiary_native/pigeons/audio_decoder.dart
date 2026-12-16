import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/audio_decoder.g.dart',
    dartPackageName: 'moodiary_native',
    kotlinOut:
        'android/src/main/kotlin/cn/yooss/moodiary_native/AudioDecoder.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'cn.yooss.moodiary_native',
      includeErrorClass: false,
    ),
    swiftOut:
        'ios/moodiary_native/Sources/moodiary_native/AudioDecoder.g.swift',
    swiftOptions: SwiftOptions(includeErrorClass: false),
  ),
)
class DecodedAudio {
  DecodedAudio({required this.pcm, required this.truncated});
  Uint8List pcm;
  bool truncated;
}

@HostApi()
abstract class AudioDecoderApi {
  /// Decodes an audio file to mono 16 kHz float32 little-endian PCM bytes.
  /// Returns null when the file cannot be decoded or contains no samples.
  /// [truncated] is true when a long recording was cut at the decoder's limit.
  @async
  DecodedAudio? decodeToPcm16k(String path);
}
