import AVFoundation
import Flutter

/// Decodes an audio file to mono 16 kHz float32 little-endian PCM bytes for on-device speech recognition.
/// Long recordings are cut at 10 minutes and flagged as truncated.
final class AudioDecoder: AudioDecoderApi {
  private static let maxOutputFrames = 16_000 * 600

  func decodeToPcm16k(path: String) async throws -> DecodedAudio? {
    let url = URL(fileURLWithPath: path)
    guard let file = try? AVAudioFile(forReading: url) else { return nil }
    let srcFormat = file.processingFormat
    if file.length == 0 { return nil }
    guard
      let dstFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
      let converter = AVAudioConverter(from: srcFormat, to: dstFormat)
    else { return nil }

    var output = Data()
    var writtenFrames = 0
    var truncated = false
    let chunk: AVAudioFrameCount = 4096
    var inputDone = false
    let capacity = AVAudioFrameCount(
      Double(file.length) * dstFormat.sampleRate / srcFormat.sampleRate) + 1024
    while !truncated {
      guard
        let outBuf = AVAudioPCMBuffer(pcmFormat: dstFormat, frameCapacity: max(capacity, 4096))
      else { break }
      var conversionError: NSError?
      let status = converter.convert(to: outBuf, error: &conversionError) { _, outStatus in
        if inputDone {
          outStatus.pointee = .endOfStream
          return nil
        }
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: chunk) else {
          inputDone = true
          outStatus.pointee = .endOfStream
          return nil
        }
        do {
          try file.read(into: inBuf, frameCount: chunk)
        } catch {
          inputDone = true
          outStatus.pointee = .endOfStream
          return nil
        }
        if inBuf.frameLength == 0 {
          inputDone = true
          outStatus.pointee = .endOfStream
          return nil
        }
        outStatus.pointee = .haveData
        return inBuf
      }
      if outBuf.frameLength > 0, let ptr = outBuf.floatChannelData?[0] {
        let remaining = Self.maxOutputFrames - writtenFrames
        let frames = min(Int(outBuf.frameLength), max(0, remaining))
        if frames > 0 {
          output.append(Data(bytes: ptr, count: frames * MemoryLayout<Float>.size))
          writtenFrames += frames
        }
        if Int(outBuf.frameLength) > frames {
          truncated = true
        }
      }
      if status == .endOfStream || status == .error { break }
      if inputDone && outBuf.frameLength == 0 { break }
    }
    guard !output.isEmpty else { return nil }
    return DecodedAudio(
      pcm: FlutterStandardTypedData(bytes: output),
      truncated: truncated)
  }
}
