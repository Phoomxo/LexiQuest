import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/screens/login_screen.dart';

void main() {
  testWidgets('LoginScreen smoke test', (WidgetTester tester) async {
    // Build LoginScreen and trigger a frame.
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    expect(find.text('LexiQuest'), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-mode-button')), findsOneWidget);
    final emailSection = find.byKey(const ValueKey('email-sign-in-section'));
    await tester.scrollUntilVisible(emailSection, 140);
    await Scrollable.ensureVisible(tester.element(emailSection), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('เข้าสู่ระบบด้วยอีเมล').hitTestable());
    await tester.pumpAndSettle();

    // Verify Email and Password TextFields are present (Thai-only labels since localization update)
    expect(find.widgetWithText(TextField, 'อีเมล'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'รหัสผ่าน'), findsOneWidget);

    // Verify the Login button (FilledButton since UI refresh)
    expect(find.widgetWithText(FilledButton, 'เข้าสู่ระบบ'), findsOneWidget);

    // Verify the registration prompt
    expect(find.textContaining('สร้างบัญชีใหม่'), findsOneWidget);
  });
}
