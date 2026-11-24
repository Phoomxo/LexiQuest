import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/runtime/app_dependencies.dart';
import 'package:vocab_learning_app/runtime/app_runtime_status.dart';
import 'package:vocab_learning_app/runtime/field_feature_registry.dart';
import 'package:vocab_learning_app/screens/cefr_reading_menu_screen.dart';
import 'package:vocab_learning_app/screens/vocabulary_assessment_screen.dart';
import 'package:vocab_learning_app/services/guest_session_service.dart';

void main() {
  testWidgets(
    'compact 200% assessment can jump, answer, submit and open history',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final database = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      try {
        await tester.runAsync(
          () => database
              .into(database.localOwners)
              .insert(
                LocalOwnersCompanion.insert(
                  id: 'assessment-guest',
                  createdAtUtcMs: 1,
                ),
              ),
        );
        await tester.pumpWidget(
          AppDependenciesScope(
            dependencies: AppDependencies(
              config: null,
              runtimeStatus: const AppRuntimeStatus(
                localData: RuntimeAvailability.ready,
                firebase: RuntimeAvailability.unavailable,
                supabase: RuntimeAvailability.unavailable,
                backends: RuntimeAvailability.unavailable,
              ),
              guestSessionService: _GuestSession(),
              database: database,
            ),
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: CefrReadingMenuScreen(
                fieldFeatures: const BuildFieldFeatureRegistry.fieldDefaults(),
                onReturnHome: () {},
              ),
            ),
          ),
        );

        final entry = find.widgetWithText(
          ListTile,
          'แบบทดสอบวัดระดับคำศัพท์ภาษาอังกฤษ',
        );
        await _tap(tester, entry);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(VocabularyAssessmentScreen), findsOneWidget);
        final start = find.byKey(const ValueKey('assessment-start'));
        await _waitFor(tester, () => start.hitTestable().evaluate().isNotEmpty);
        await _tap(tester, start);
        await _waitFor(
          tester,
          () => find.textContaining('เวลาที่ใช้').evaluate().isNotEmpty,
        );
        await _ensureInAssessment(tester, find.text('bread'));

        await _tap(
          tester,
          find.text('เลือกหมายเลขข้อ'),
          scrollable: _assessmentScrollable,
          scrollDelta: -150,
        );
        await tester.pump(const Duration(milliseconds: 300));
        final lastQuestion = find.byKey(const ValueKey('assessment-jump-29'));
        await _tap(tester, lastQuestion, scrollable: _assessmentScrollable);
        await _waitFor(tester, () => lastQuestion.evaluate().isEmpty);
        await _ensureInAssessment(tester, find.text('vicissitude'));
        final option = find.byKey(const ValueKey('assessment-option-0'));
        await _tap(tester, option);
        await _waitFor(tester, () => tester.widget<ListTile>(option).selected);

        await _tap(tester, find.byKey(const ValueKey('assessment-submit')));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.text('ยังไม่ตอบ 29 ข้อ ข้อที่เว้นจะไม่ได้คะแนน'),
          findsOneWidget,
        );
        await _tap(tester, find.text('ยืนยันส่งคำตอบ'));
        await _waitFor(
          tester,
          () => find.text('ผลแบบทดสอบ').evaluate().isNotEmpty,
        );
        expect(find.text('คะแนนถ่วงน้ำหนัก 6 จาก 105 คะแนน'), findsOneWidget);

        await _tap(tester, find.text('กลับไปที่ประวัติแบบทดสอบ'));
        await _waitFor(tester, () => start.hitTestable().evaluate().isNotEmpty);
        await _ensureInAssessment(tester, find.text('ประวัติล่าสุด'));
        await _tap(tester, find.widgetWithText(ListTile, '6 จาก 105 คะแนน'));
        expect(find.text('คะแนนถ่วงน้ำหนัก 6 จาก 105 คะแนน'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(database.close);
      }
    },
  );
}

Future<void> _waitFor(WidgetTester tester, bool Function() predicate) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 25));
    expect(find.text('เปิดแบบทดสอบไม่สำเร็จ'), findsNothing);
    expect(
      find.text('บันทึกไม่สำเร็จ ลองอีกครั้งหรือเปิดสถานะที่บันทึกล่าสุด'),
      findsNothing,
    );
    if (predicate()) return;
  }
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data);
  fail('Timed out waiting for assessment state. Rendered text: $texts');
}

Future<void> _tap(
  WidgetTester tester,
  Finder finder, {
  Finder? scrollable,
  double scrollDelta = 180,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      scrollDelta,
      scrollable: scrollable ?? find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder.hitTestable().first);
  await tester.pump();
}

Future<void> _ensureInAssessment(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: _assessmentScrollable,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  expect(finder.hitTestable(), findsOneWidget);
}

Finder get _assessmentScrollable => find.descendant(
  of: find.byKey(const ValueKey('assessment-content')),
  matching: find.byType(Scrollable),
);

final class _GuestSession extends Fake implements GuestSessionService {}
