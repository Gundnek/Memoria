import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';

import 'support/pump.dart';

class _VideoPort implements VideoPlaybackPort {
  final initialized = Completer<void>();
  final events = StreamController<VideoPortSnapshot>.broadcast();
  @override
  Stream<VideoPortSnapshot> get snapshots => events.stream;
  @override
  VideoPortSnapshot get snapshot => const VideoPortSnapshot(
    isInitialized: true,
    isPlaying: false,
    isBuffering: false,
    isCompleted: false,
    position: Duration.zero,
    duration: Duration(seconds: 10),
    width: 200,
    height: 100,
    rotationDegrees: 0,
    errorMessage: null,
  );
  @override
  Future<void> initialize() => initialized.future;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> setLooping(bool looping) async {}
  @override
  Future<void> dispose() => events.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('video note button closes the player before opening the note', (
    tester,
  ) async {
    final port = _VideoPort();
    late BuildContext origin;
    await tester.pumpWidget(
      muiTestApp(
        Builder(
          builder: (context) {
            origin = context;
            return const Text('origin');
          },
        ),
      ),
    );
    final calls = <String>[];
    final shown = MVideoPlayerPage.show(
      origin,
      videoPath: '/video.mp4',
      initialAspect: 16 / 9,
      portFactory: (_) => port,
      surfaceBuilder: (_) => const SizedBox(),
      ambientPorts: const {},
      onOpenNote: () {
        calls.add('note');
        unawaited(
          Navigator.of(origin).push<void>(
            PageRouteBuilder(pageBuilder: (_, _, _) => const Text('note page')),
          ),
        );
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    port.initialized.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(MVideoPlayerPage), findsOneWidget);
    expect(find.byTooltip(l10n.ui.openNote), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.ui.openNote));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(MVideoPlayerPage), findsNothing);
    expect(find.text('note page'), findsOneWidget);
    expect(calls, ['note']);
    await shown;
    expect(tester.takeException(), isNull);
  });
}
