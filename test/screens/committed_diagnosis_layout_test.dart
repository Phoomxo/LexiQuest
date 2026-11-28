import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/widgets/astra_feedback_sheet.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('NotoSansThai')
          ..addFont(rootBundle.load('assets/fonts/NotoSansThai-Variable.ttf')))
        .load();
  });
  for (final (width, scale, hasClinic, useRow) in [
    (320.0, 1.0, true, true),
    (320.0, 1.6, true, false),
    (320.0, 2.0, true, false),
    (300.0, 1.0, true, false),
    (320.0, 1.0, false, false),
  ]) {
    testWidgets(
      'diagnosis actions at width $width, scale $scale, clinic $hasClinic',
      (tester) async {
        tester.view
          ..physicalSize = Size(width, 640)
          ..devicePixelRatio = 1
          ..padding = const FakeViewPadding(bottom: 24);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        var clinicOpened = false;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: LexiFeedbackSheet.diagnosis(
                targetWord: 'dog',
                explanation: 'สังเกตความหมายของ dog ในข้อนี้',
                collocations: const [
                  AstraCollocationPill(
                    phrase: 'apple',
                    note: 'คุณเลือกข้อนี้',
                    isCorrect: false,
                  ),
                  AstraCollocationPill(phrase: 'canine', note: 'คำตอบที่ถูก'),
                ],
                onOpenClinic: hasClinic ? () => clinicOpened = true : null,
              ),
            ),
          ),
        );
        final diagnosis = find.text('วิเคราะห์คำตอบ · dog');
        await tester.tap(diagnosis);
        await tester.pumpAndSettle();
        expect(find.text('คุณเลือกข้อนี้'), findsOneWidget);
        expect(find.text('คำตอบที่ถูก'), findsOneWidget);
        expect(find.byIcon(Icons.close), findsNWidgets(2));
        expect(find.byIcon(Icons.check), findsOneWidget);

        final resume = find.widgetWithText(FilledButton, 'กลับไปฝึกต่อ');
        final clinic = find.widgetWithText(OutlinedButton, 'ส่งเข้าคลินิกซ่อม');
        await tester.ensureVisible(resume);
        await tester.pumpAndSettle();
        final resumeRect = tester.getRect(resume);
        expect(resumeRect.height, greaterThanOrEqualTo(48));
        expect(resumeRect.bottom, lessThanOrEqualTo(616));
        expect(
          resumeRect.width,
          closeTo(useRow ? (width - 56) / 2 : width - 48, 0.1),
        );
        if (hasClinic) {
          final clinicRect = tester.getRect(clinic);
          expect(clinicRect.width, resumeRect.width);
          if (useRow) {
            expect(clinicRect.center.dy, resumeRect.center.dy);
            expect(resumeRect.left - clinicRect.right, 8);
          } else {
            expect(clinicRect.left, resumeRect.left);
            expect(resumeRect.top - clinicRect.bottom, 8);
          }
          await tester.tap(clinic.hitTestable());
          await tester.pumpAndSettle();
          expect(clinicOpened, isTrue);
        } else {
          expect(clinic, findsNothing);
          await tester.tap(resume.hitTestable());
          await tester.pumpAndSettle();
        }
        expect(resume, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
