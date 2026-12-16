import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_ml/moodiary_ml.dart';

void main() {
  test('语音模型清单字段完整且 id 唯一', () {
    expect(speechModelCatalog, isNotEmpty);
    final ids = speechModelCatalog.map((spec) => spec.id).toSet();
    expect(ids.length, speechModelCatalog.length);
    for (final spec in speechModelCatalog) {
      expect(spec.displayName, isNotEmpty);
      expect(spec.modelFileName, endsWith('.onnx'));
      expect(spec.tokensFileName, endsWith('.tokens.txt'));
      for (final path in [spec.modelHfPath, spec.tokensHfPath]) {
        expect(path, isNot(startsWith('http')));
        expect(path, contains('/resolve/'));
      }
      expect(spec.sizeBytes, greaterThan(1024 * 1024));
      expect(SpeechModelManager.byId(spec.id), same(spec));
    }
    expect(SpeechModelManager.byId('nope'), isNull);
  });
}
