import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/features/gemini/domain/gemini_contracts.dart';
import 'package:vocab_learning_app/runtime/app_dependencies.dart';
import 'package:vocab_learning_app/runtime/app_runtime_status.dart';
import 'package:vocab_learning_app/runtime/field_feature.dart';
import 'package:vocab_learning_app/runtime/field_feature_registry.dart';
import 'package:vocab_learning_app/screens/ai_tutor_screen.dart';
import 'package:vocab_learning_app/screens/main_navigation_screen.dart';
import 'package:vocab_learning_app/services/guest_session_service.dart';

const _draft = 'How do I ask for a ticket?';
const _firstOwner = GeminiScope(
  ownerId: 'synthetic-owner-a',
  firebaseUid: 'synthetic-account-a',
  isAnonymous: false,
);
const _secondOwner = GeminiScope(
  ownerId: 'synthetic-owner-b',
  firebaseUid: 'synthetic-account-b',
  isAnonymous: false,
);
const _composerKey = ValueKey<String>('ai-tutor-input');

void main() {
  testWidgets('the menu restores only the verified owner’s unsent draft', (
    tester,
  ) async {
    final tutor = await _pumpShell(tester);
    await _openTutor(tester);
    await tester.enterText(find.byKey(_composerKey), _draft);
    await tester.pump();

    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    await _openTutor(tester);
    expect(_composer(tester).text, _draft);

    // Simulate a different account binding while the app has no live route.
    tutor.scope = _secondOwner;
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    await _openTutor(tester);
    expect(_composer(tester).text, isEmpty);

    // The unmatched payload has been discarded, even if the first owner returns.
    tutor.scope = _firstOwner;
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    await _openTutor(tester);
    expect(_composer(tester).text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending sent message is not restored as a draft', (
    tester,
  ) async {
    final tutor = await _pumpShell(tester);
    await _openTutor(tester);
    await tester.enterText(find.byKey(_composerKey), _draft);
    await tester.tap(find.byKey(const ValueKey<String>('ai-tutor-send')));
    await tester.pump();
    expect(tutor.sent, [_draft]);

    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    await _openTutor(tester);
    expect(_composer(tester).text, isEmpty);
    expect(find.text(_draft), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an active owner switch discards the previous composer draft', (
    tester,
  ) async {
    final tutor = await _pumpShell(tester);
    await _openTutor(tester);
    await tester.enterText(find.byKey(_composerKey), _draft);
    await tester.pump();

    tutor.switchOwner(_secondOwner);
    await tester.pumpAndSettle();
    expect(_composer(tester).text, isEmpty);

    tutor.switchOwner(_firstOwner);
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    await _openTutor(tester);
    expect(_composer(tester).text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Future<_Tutor> _pumpShell(WidgetTester tester) async {
  final tutor = _Tutor();
  addTearDown(tutor.events.close);
  final dependencies = AppDependencies(
    runtimeStatus: const AppRuntimeStatus(
      localData: RuntimeAvailability.ready,
      firebase: RuntimeAvailability.ready,
      supabase: RuntimeAvailability.unavailable,
      backends: RuntimeAvailability.ready,
    ),
    config: null,
    guestSessionService: _GuestSession(),
    geminiTutor: tutor,
  );
  await tester.pumpWidget(
    RootRestorationScope(
      restorationId: 'lexiquest-tutor-ui',
      child: AiTutorDraftRestorationScope(
        tutor: tutor,
        child: AppDependenciesScope(
          dependencies: dependencies,
          child: const MaterialApp(
            home: MainNavigationScreen(
              featureRegistry: BuildFieldFeatureRegistry({
                FieldFeature.aiTutor: FieldFeatureState.enabled,
              }),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tutor;
}

Future<void> _openTutor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('shell-drawer-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('ผู้ช่วยฝึกภาษาอังกฤษ').hitTestable());
  await tester.pumpAndSettle();
  expect(find.byType(AiTutorScreen), findsOneWidget);
}

TextEditingController _composer(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_composerKey)).controller!;

class _GuestSession extends Fake implements GuestSessionService {}

class _Tutor extends Fake implements GeminiTutorController {
  @override
  GeminiScope? scope = _firstOwner;

  @override
  int epoch = 0;

  final events = StreamController<int>.broadcast(sync: true);
  final sent = <String>[];

  @override
  Stream<int> get invalidations => events.stream;

  void switchOwner(GeminiScope owner) {
    scope = owner;
    events.add(++epoch);
  }

  @override
  Future<GeminiSettingsStatus> loadSettings() async =>
      const GeminiSettingsStatus(
        hasKey: true,
        providerConsent: true,
        shareLearningSummary: false,
      );

  @override
  Future<GeminiTutorReply> reply({
    required String scenario,
    required String learnerMessage,
    GeminiTutorMode mode = GeminiTutorMode.guided,
    GeminiCancellation? cancellation,
  }) async {
    sent.add(learnerMessage);
    await cancellation!.whenCancelled;
    throw const GeminiException(GeminiFailureCode.cancelled);
  }
}
