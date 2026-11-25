import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/screens/boss_battle_screen.dart';

void main() {
  testWidgets('compact spell attack accepts IME input in nine letter cells', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(home: BossBattleScreen(onChooseGame: () {})),
    );
    final first = tester.getRect(find.byKey(const ValueKey('boss-letter-0')));
    final last = tester.getRect(find.byKey(const ValueKey('boss-letter-8')));
    expect(first.top, last.top);
    expect(first.right, lessThan(last.left));
    await tester.enterText(find.byType(TextField), 'ephemeral');
    await tester.ensureVisible(find.text('ส่งคำตอบ'));
    await tester.tap(find.text('ส่งคำตอบ'));
    await tester.pumpAndSettle();
    expect(find.text('พลังคู่ต่อสู้ 65'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('only the current correctly spelled word reduces HP', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: BossBattleScreen(onChooseGame: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('พลังคู่ต่อสู้ 100'), findsOneWidget);
    expect(find.text('คำที่ 1 จาก 3'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ephemral');
    await tester.ensureVisible(find.text('ส่งคำตอบ'));
    await tester.tap(find.text('ส่งคำตอบ'));
    await tester.pumpAndSettle();
    expect(find.text('หลังตัว m ยังมีตัว e'), findsOneWidget);
    expect(find.text('พลังคู่ต่อสู้ 100'), findsOneWidget);

    await tester.tap(find.text('แก้คำตอบ'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'ephemral',
    );
    await tester.enterText(find.byType(TextField), ' Ephemeral ');
    await tester.ensureVisible(find.text('ส่งคำตอบ'));
    await tester.tap(find.text('ส่งคำตอบ'));
    await tester.pumpAndSettle();

    expect(find.text('พลังคู่ต่อสู้ 65'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .65,
    );
    expect(find.text('Vocab Golem'), findsOneWidget);
    expect(find.text('คำที่ 2 จาก 3'), findsOneWidget);
    expect(find.text('ผ่านแล้ว 1 จาก 3 คำ'), findsOneWidget);
  });
}
