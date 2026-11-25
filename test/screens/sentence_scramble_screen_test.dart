import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/screens/sentence_scramble_screen.dart';
import 'package:vocab_learning_app/voice/voice_models.dart';
import 'package:vocab_learning_app/features/voice/application/voice_use_cases.dart';
import 'package:vocab_learning_app/voice/voice_provider.dart';

class FakeVoiceProvider implements VoiceProvider {
  final List<VoiceRequest> spokenRequests = [];

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) async {
    spokenRequests.add(request);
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
    'SentenceScrambleScreen allows word selection and sentence checking',
    (WidgetTester tester) async {
      final fakeVoice = FakeVoiceProvider();
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: SentenceScrambleScreen(
            targetSentence: 'cat is sleeping',
            voice: VoiceUseCases(fakeVoice),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('เรียงประโยคภาษาอังกฤษ'), findsOneWidget);
      expect(fakeVoice.spokenRequests.length, 1);
      final check = find.widgetWithText(FilledButton, 'ตรวจประโยค');
      final reset = find.widgetWithText(OutlinedButton, 'เริ่มใหม่');
      expect(check.hitTestable(), findsOneWidget);
      expect(reset.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(check).dy, lessThanOrEqualTo(616));
      expect(tester.getBottomRight(reset).dy, lessThanOrEqualTo(616));
      final checkPosition = tester.getTopLeft(check);
      Future<void> tap(String label) async {
        final target = find.text(label);
        if (target.evaluate().isEmpty) {
          await tester.scrollUntilVisible(target, 120);
        }
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(target.hitTestable());
        await tester.pumpAndSettle();
      }

      await tap('cat');
      await tap('เอาคำล่าสุดออก');
      await tap('cat');
      await tap('is');
      await tap('sleeping');
      expect(tester.getTopLeft(check), checkPosition);
      await tester.tap(check.hitTestable());
      await tester.pumpAndSettle();
      final result = find.text('ถูกต้อง! (Great job)');
      await tester.scrollUntilVisible(result, 120);
      expect(result, findsOneWidget);
      expect(find.textContaining('ประโยคนี้มี 3 คำ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
