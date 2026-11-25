import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/screens/dictation_quiz_screen.dart';
import 'package:vocab_learning_app/voice/voice_models.dart';
import 'package:vocab_learning_app/features/voice/application/voice_use_cases.dart';
import 'package:vocab_learning_app/voice/voice_provider.dart';

class FakeVoiceProvider implements VoiceProvider {
  FakeVoiceProvider({this.fail = false});

  final bool fail;
  final List<VoiceRequest> spokenRequests = [];
  int stopCalls = 0;

  @override
  Future<VoicePlaybackResult> speak(VoiceRequest request) async {
    spokenRequests.add(request);
    if (fail) {
      throw const VoiceFailure(
        category: VoiceFailureCategory.playback,
        message: 'Playback unavailable',
      );
    }
    return const VoicePlaybackResult(
      requestedEngine: VoiceEngine.omniVoice,
      actualEngine: VoiceEngine.omniVoice,
      usedFallback: false,
      cacheHit: false,
    );
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

void main() {
  testWidgets('check remains above the IME at 320 × 640 and 2x', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await _openWord(tester, VoiceUseCases(FakeVoiceProvider()), textScale: 2);
    await tester.scrollUntilVisible(find.text('ลองเขียนคำที่ได้ยิน'), 180);
    await _tap(tester, 'ลองเขียนคำที่ได้ยิน');
    final input = find.byType(TextField);
    await tester.scrollUntilVisible(input, 150);
    await tester.enterText(input, 'station');
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    final check = find.text('ตรวจคำตอบ');
    expect(check.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(check).dy, lessThan(350));
    await tester.tap(check);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('สะกดถูกแล้ว'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'DictationQuizScreen automatically plays word at 1.0x speed on start',
    (WidgetTester tester) async {
      final fakeVoice = FakeVoiceProvider();

      await tester.pumpWidget(
        MaterialApp(
          home: DictationQuizScreen(
            targetWord: 'elephant',
            voice: VoiceUseCases(fakeVoice),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(fakeVoice.spokenRequests.length, 1);
      final req = fakeVoice.spokenRequests.first;
      expect(req.text, 'elephant');
      expect(req.speed, 1.0);
    },
  );

  testWidgets('Tapping Slow-Mo button triggers 0.75x speed request', (
    WidgetTester tester,
  ) async {
    final fakeVoice = FakeVoiceProvider();

    await tester.pumpWidget(
      MaterialApp(
        home: DictationQuizScreen(
          targetWord: 'elephant',
          voice: VoiceUseCases(fakeVoice),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final slowMoFinder = find.byIcon(Icons.slow_motion_video);
    expect(slowMoFinder, findsOneWidget);

    await tester.tap(slowMoFinder);
    await tester.pumpAndSettle();

    expect(fakeVoice.spokenRequests.length, 2);
    expect(fakeVoice.spokenRequests[1].speed, 0.75);
  });

  testWidgets('Typing correct word displays success feedback', (
    WidgetTester tester,
  ) async {
    final fakeVoice = FakeVoiceProvider();

    await tester.pumpWidget(
      MaterialApp(
        home: DictationQuizScreen(
          targetWord: 'elephant',
          voice: VoiceUseCases(fakeVoice),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final inputFinder = find.byType(TextField);
    await tester.scrollUntilVisible(
      inputFinder,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inputFinder, findsOneWidget);
    final firstTile = find.byKey(const ValueKey('dictation-letter-0'));
    final lastTile = find.byKey(const ValueKey('dictation-letter-7'));
    expect(tester.getTopLeft(firstTile).dy, tester.getTopLeft(lastTile).dy);
    expect(
      tester.getTopLeft(firstTile).dx,
      lessThan(tester.getTopLeft(lastTile).dx),
    );
    await tester.enterText(inputFinder, 'elephant');
    await tester.tap(find.text('ตรวจคำตอบ'));
    await tester.pumpAndSettle();

    expect(find.text('สะกดถูกแล้ว'), findsOneWidget);
    expect(find.text('elephant'), findsOneWidget);
  });

  testWidgets('selected word plays only on request and returns to its detail', (
    tester,
  ) async {
    final voice = FakeVoiceProvider();
    await _openWord(tester, VoiceUseCases(voice));
    expect(voice.spokenRequests, isEmpty);
    expect(find.text('station'), findsNothing);
    expect(find.text('ปกติ'), findsOneWidget);
    final speed = find.widgetWithText(Badge, 'ปกติ');
    final audioCard = find.ancestor(of: speed, matching: find.byType(Card));
    expect(
      tester.getTopRight(audioCard).dx - tester.getTopRight(speed).dx,
      lessThanOrEqualTo(20),
    );
    final header = find.ancestor(
      of: find.text('ฟังเสียงแล้วสะกดคำศัพท์'),
      matching: find.byType(Card),
    );
    final lead = find.text('ลองฟัง แล้วพิมพ์คำที่ได้ยิน');
    expect(
      tester.getTopLeft(lead).dy - tester.getBottomRight(header).dy,
      greaterThanOrEqualTo(12),
    );

    await _tap(tester, 'ฟังด้วยความเร็วปกติ');
    await _tap(tester, 'ฟังช้าลง');
    expect(find.text('0.75x'), findsOneWidget);
    expect(find.text('ความเร็ว 0.75 เท่า'), findsOneWidget);
    expect(voice.spokenRequests.map((request) => request.text), [
      'station',
      'station',
    ]);
    expect(voice.spokenRequests.map((request) => request.speed), [1, .75]);
    await _tap(tester, 'ลองเขียนคำที่ได้ยิน');
    await tester.enterText(find.byType(TextField), ' Station ');
    await _tap(tester, 'ตรวจคำตอบ');
    expect(find.text('สะกดถูกแล้ว'), findsOneWidget);
    expect(find.text('station'), findsOneWidget);
    expect(find.text('สถานี'), findsOneWidget);
    await _tap(tester, 'กลับไปดูคำเดิม');
    expect(find.text('รายละเอียด station'), findsOneWidget);
    expect(voice.stopCalls, 1);
  });

  testWidgets('failed playback exposes meaning and preserves typo on edit', (
    tester,
  ) async {
    final voice = FakeVoiceProvider(fail: true);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openWord(tester, VoiceUseCases(voice), textScale: 2);

    await _tap(tester, 'ฟังด้วยความเร็วปกติ');
    expect(find.text('ตอนนี้ฟังเสียงไม่ได้'), findsOneWidget);
    await _tap(tester, 'เปิดคำใบ้แทน');
    expect(find.text('สถานี'), findsOneWidget);
    final contextualHint = find.text('Meet me at the ____.');
    await tester.scrollUntilVisible(contextualHint, 140);
    await tester.pumpAndSettle();
    expect(contextualHint.hitTestable(), findsOneWidget);
    await _tap(tester, 'ลองเขียนคำ');
    final input = find.byType(TextField);
    await tester.scrollUntilVisible(
      input,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(input, 'staton');
    await _tap(tester, 'ตรวจคำตอบ');
    expect(find.text('ยังขาดตัว i'), findsOneWidget);
    expect(find.text('staton'), findsOneWidget);
    await _tap(tester, 'แก้คำตอบ');
    await tester.scrollUntilVisible(
      input,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<TextField>(input).controller!.text, 'staton');
    await tester.enterText(input, 'station');
    await _tap(tester, 'ตรวจคำตอบ');
    expect(find.text('สะกดถูกแล้ว'), findsOneWidget);
    await _tap(tester, 'ลองฟังคำนี้อีกครั้ง');
    expect(find.text('ฟังแล้วเขียน'), findsOneWidget);
    expect(find.text('station'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _openWord(
  WidgetTester tester,
  VoiceUseCases voice, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DictationQuizScreen(
                  targetWord: 'station',
                  meaning: 'สถานี',
                  partOfSpeech: 'คำนาม',
                  categoryName: 'การเดินทาง',
                  voice: voice,
                  autoPlay: false,
                ),
              ),
            ),
            child: const Text('รายละเอียด station'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, 'รายละเอียด station');
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  if (button.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      button,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(tester.element(button), alignment: .5);
  await tester.pump();
  await tester.tap(button.hitTestable());
  await tester.pumpAndSettle();
}
