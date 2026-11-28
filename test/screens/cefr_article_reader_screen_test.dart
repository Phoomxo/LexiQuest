import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/screens/cefr_article_reader_screen.dart';
import 'package:vocab_learning_app/voice/voice_models.dart';
import 'package:vocab_learning_app/features/voice/application/voice_use_cases.dart';
import 'package:vocab_learning_app/voice/voice_provider.dart';

class FakeVoiceProvider implements VoiceProvider {
  final List<VoiceRequest> requests = [];

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) async {
    requests.add(request);
    return const VoicePlaybackResult(
      requestedEngine: VoiceEngine.omniVoice,
      actualEngine: VoiceEngine.omniVoice,
      usedFallback: false,
      cacheHit: false,
    );
  }

  @override
  Future<void> stop() async {}
}

void main() {
  testWidgets(
    'CefrArticleReaderScreen renders words and handles word tap speech',
    (WidgetTester tester) async {
      final fakeVoice = FakeVoiceProvider();
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: CefrArticleReaderScreen(
            title: 'Learning Languages',
            content: 'Practice brings great opportunity for everyone',
            cefrLevel: 'B1',
            voice: VoiceUseCases(fakeVoice),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Learning Languages'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Practice'), 150);
      final token = find.widgetWithText(TextButton, 'Practice');
      final tokenSize = tester.getSize(token);
      expect(tokenSize.width, greaterThanOrEqualTo(48));
      expect(tokenSize.height, greaterThanOrEqualTo(48));

      await tester.tap(token);
      await tester.pumpAndSettle();

      expect(fakeVoice.requests.length, 1);
      expect(fakeVoice.requests.first.text, 'Practice');
      expect(find.text('คำที่เลือก Practice'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Practice')).style?.decoration,
        TextDecoration.underline,
      );
      expect(
        find.ancestor(
          of: token,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );
      final replay = find.widgetWithIcon(IconButton, Icons.volume_up_outlined);
      await tester.scrollUntilVisible(replay, 150);
      await Scrollable.ensureVisible(tester.element(replay), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(replay.hitTestable());
      await tester.pumpAndSettle();
      expect(fakeVoice.requests.map((request) => request.text), [
        'Practice',
        'Practice',
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
