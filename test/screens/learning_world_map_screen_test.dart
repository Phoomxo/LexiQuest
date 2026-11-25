import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/features/identity/data/drift_local_owner_repository.dart';
import 'package:vocab_learning_app/features/learning/application/learning_use_cases.dart';
import 'package:vocab_learning_app/features/learning/application/vocabulary_assessment_use_cases.dart';
import 'package:vocab_learning_app/features/learning/data/drift_learning_repository.dart';
import 'package:vocab_learning_app/features/learning/data/drift_vocabulary_assessment_repository.dart';
import 'package:vocab_learning_app/features/learning/domain/learning_models.dart';
import 'package:vocab_learning_app/features/learning/domain/vocabulary_assessment.dart';
import 'package:vocab_learning_app/features/progress/application/progress_use_cases.dart';
import 'package:vocab_learning_app/features/progress/data/drift_progress_queries.dart';
import 'package:vocab_learning_app/features/quest/data/drift_quest_progress_reader.dart';
import 'package:vocab_learning_app/features/quest/data/drift_quest_repository.dart';
import 'package:vocab_learning_app/features/rewards/application/reward_use_cases.dart';
import 'package:vocab_learning_app/features/rewards/data/drift_reward_repository.dart';
import 'package:vocab_learning_app/features/vocabulary/application/vocabulary_use_cases.dart';
import 'package:vocab_learning_app/features/vocabulary/data/drift_vocabulary_repository.dart';
import 'package:vocab_learning_app/runtime/app_build_info.dart';
import 'package:vocab_learning_app/runtime/app_dependencies.dart';
import 'package:vocab_learning_app/runtime/app_runtime_status.dart';
import 'package:vocab_learning_app/screens/learning_world_map_screen.dart';
import 'package:vocab_learning_app/screens/vocabulary_assessment_screen.dart';
import 'package:vocab_learning_app/services/guest_session_service.dart';

void main() {
  testWidgets('LearningWorldMapScreen renders CEFR campaign nodes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LearningWorldMapScreen()));
    await tester.pumpAndSettle();

    expect(find.text('แผนที่หลักสูตร CEFR'), findsOneWidget);
    expect(find.text('A1 เกาะเริ่มต้น'), findsOneWidget);
  });

  testWidgets('campaign node opens the matching CEFR level', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LearningWorldMapScreen()));
    await tester.pumpAndSettle();

    final level = find.byKey(const ValueKey('world-map-stage:B2'));
    await _tapMap(tester, level);
    await tester.pumpAndSettle();

    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabs.controller?.index, 4);
    expect(find.text('ระดับ B2'), findsOneWidget);
  });

  testWidgets('320dp map initially exposes the trail and reward chest', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LearningWorldMapScreen(),
          bottomNavigationBar: SizedBox(height: 90),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byType(ListView));
    for (final level in ['A1', 'A2', 'B1', 'chest']) {
      final face = tester.getRect(
        find.byKey(ValueKey('world-map-face:$level')),
      );
      expect(
        viewport.intersect(face),
        face,
        reason: 'Full $level face above fold',
      );
    }
    expect(find.text('เลือกคำตัวอย่างทุกระดับ'), findsNothing);
    await _tapMap(tester, find.text('กิจกรรมถัดไป'));
    await tester.pumpAndSettle();
    expect(find.text('เลือกคำตัวอย่างทุกระดับ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('roadmap does not invent locked progress and supports dark 2x', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: LearningWorldMapScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstStage = find.byKey(const ValueKey('world-map-stage:A1'));
    await tester.scrollUntilVisible(firstStage, 150);
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(
      find.descendant(
        of: firstStage,
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('journey recommends the active owner’s real review work', (
    tester,
  ) async {
    final database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    var now = DateTime.utc(2026, 11, 20);
    var nextId = 0;
    String generateId() => 'world-map-${++nextId}';
    final owners = DriftLocalOwnerRepository(
      database,
      generateId: generateId,
      nowUtc: () => now,
    );
    final vocabulary = VocabularyUseCases(
      owners: owners,
      vocabulary: DriftVocabularyRepository(database),
      generateId: generateId,
      nowUtc: () => now,
    );
    final repository = DriftLearningRepository(database);
    final learning = LearningUseCases(
      owners: owners,
      repository: repository,
      generateId: generateId,
      nowUtc: () => now,
      buildInfo: const AppBuildInfo(version: 'test', buildId: 'test'),
    );
    final dependencies = AppDependencies(
      runtimeStatus: const AppRuntimeStatus(
        localData: RuntimeAvailability.ready,
        firebase: RuntimeAvailability.unavailable,
        supabase: RuntimeAvailability.unavailable,
        backends: RuntimeAvailability.unavailable,
      ),
      config: null,
      guestSessionService: _GuestSession(),
      database: database,
      localOwners: owners,
      vocabulary: vocabulary,
      learning: learning,
      progress: ProgressUseCases(
        owners: owners,
        queries: DriftProgressQueries(database),
        nowUtc: () => now,
      ),
    );

    try {
      await tester.runAsync(() async {
        final owner = await owners.getOrCreateActiveOwner();
        final category = await vocabulary.createCategory('การเดินทาง');
        final station = await vocabulary.createWord(
          CreateWordCommand(
            categoryId: category.id,
            spelling: 'station',
            meaning: 'สถานี',
            partOfSpeech: 'noun',
          ),
        );
        await vocabulary.createWord(
          CreateWordCommand(
            categoryId: category.id,
            spelling: 'platform',
            meaning: 'ชานชาลา',
            partOfSpeech: 'noun',
          ),
        );
        await repository.startSession(
          LearningSessionDraft(
            id: 'world-map-review',
            ownerId: owner.id,
            activityType: 'srsReview',
            startedAtUtc: now,
            appVersion: 'test',
            buildId: 'test',
          ),
        );
        await learning.recordAnswer(
          sessionId: 'world-map-review',
          wordId: station.id,
          promptMode: 'srsRecall',
          isCorrect: true,
          responseTimeMs: null,
          attemptNumber: 1,
          srsRecallSnapshot: (
            spelling: 'station',
            meaning: 'สถานี',
            partOfSpeech: 'noun',
          ),
        );
        await learning.finishSession('world-map-review');
        now = now.add(const Duration(days: 2));
      });

      await tester.pumpWidget(
        AppDependenciesScope(
          dependencies: dependencies,
          child: const MaterialApp(home: LearningWorldMapScreen()),
        ),
      );
      final review = find.text('เปิดศูนย์ทบทวน');
      await _tapMap(tester, find.text('กิจกรรมถัดไป'));
      await _waitFor(tester, review);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('พร้อมฝึกนึกคำ station จากชุด การเดินทาง'),
        findsOneWidget,
      );
      expect(find.text('คำที่ถึงกำหนด 1 คำ'), findsOneWidget);

      await tester.tap(review);
      await _waitFor(tester, find.text('ฝึกให้จำได้ด้วยตัวเอง'));
      await tester.pageBack();
      await _waitFor(tester, review);

      await tester.runAsync(
        () => database.transaction(() async {
          await database
              .update(database.localOwners)
              .write(const LocalOwnersCompanion(isActive: Value(false)));
          await database
              .into(database.localOwners)
              .insert(
                LocalOwnersCompanion.insert(
                  id: 'local:world-map-other-owner',
                  createdAtUtcMs: now.millisecondsSinceEpoch,
                ),
              );
        }),
      );
      await _waitFor(tester, find.text('คำที่ถึงกำหนด 0 คำ'));
      expect(review, findsNothing);
      expect(find.textContaining('station'), findsNothing);
      expect(
        find.byKey(const ValueKey('world-map-assessment')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(
        () => database.close().timeout(const Duration(seconds: 5)),
      );
    }
  });

  testWidgets('compact trail locks stages and claims the verified chest once', (
    tester,
  ) async {
    tz.initializeTimeZones();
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
    final now = DateTime.utc(2026, 11, 10, 12);
    const buildInfo = AppBuildInfo(version: 'test', buildId: 'test');
    var sequence = 0;
    String nextId() => 'map-${++sequence}';
    final owners = DriftLocalOwnerRepository(
      database,
      generateId: nextId,
      nowUtc: () => now,
    );
    final assessment = VocabularyAssessmentUseCases(
      repository: DriftVocabularyAssessmentRepository(database, buildInfo),
      now: () => now,
      createId: nextId,
    );
    try {
      final fixture = (await tester.runAsync(() async {
        final owner = await owners.getOrCreateActiveOwner();
        final vocabulary = VocabularyUseCases(
          owners: owners,
          vocabulary: DriftVocabularyRepository(database),
          generateId: nextId,
          nowUtc: () => now,
        );
        final category = await vocabulary.createCategory('การเดินทาง');
        final word = await vocabulary.createWord(
          CreateWordCommand(
            categoryId: category.id,
            spelling: 'station',
            meaning: 'สถานี',
            partOfSpeech: 'noun',
          ),
        );
        final catalog = await DriftQuestRepository(
          database,
        ).installAnswerCatalog();
        final learning = DriftLearningRepository(
          database,
          questCatalog: catalog,
          questVisible: () => true,
        );
        await learning.startSession(
          LearningSessionDraft(
            id: 'map-quest-session',
            ownerId: owner.id,
            activityType: 'quiz',
            startedAtUtc: now,
            appVersion: 'test',
            buildId: 'test',
          ),
        );
        for (var index = 0; index < 5; index++) {
          await learning.recordAnswer(
            RecordAnswerCommand(
              id: 'map-quest-answer-$index',
              ownerId: owner.id,
              sessionId: 'map-quest-session',
              wordId: word.id,
              promptMode: 'meaningChoice',
              isCorrect: true,
              responseTimeMs: 100,
              attemptNumber: index + 1,
              occurredAtUtc: now,
            ),
          );
        }
        final rewards = RewardUseCases(
          owners: owners,
          repository: DriftRewardRepository(
            database,
            questCatalog: catalog,
            questVisible: () => true,
            nowUtc: () => now,
          ),
          generateId: nextId,
          nowUtc: () => now,
        );
        return (
          ownerId: owner.id,
          rewards: rewards,
          dependencies: AppDependencies(
            runtimeStatus: const AppRuntimeStatus(
              localData: RuntimeAvailability.ready,
              firebase: RuntimeAvailability.unavailable,
              supabase: RuntimeAvailability.unavailable,
              backends: RuntimeAvailability.unavailable,
            ),
            config: null,
            guestSessionService: _GuestSession(),
            database: database,
            localOwners: owners,
            rewards: rewards,
            progress: ProgressUseCases(
              owners: owners,
              queries: DriftProgressQueries(
                database,
                questReader: DriftQuestProgressReader(
                  database,
                  catalog: catalog,
                ),
                questVisible: () => true,
              ),
              nowUtc: () => now,
            ),
          ),
        );
      }))!;
      await tester.pumpWidget(
        AppDependenciesScope(
          dependencies: fixture.dependencies,
          child: MaterialApp(
            theme: ThemeData.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const LearningWorldMapScreen(),
          ),
        ),
      );
      await _waitFor(tester, find.text('ผ่าน 0 จาก 6 ด่าน'));
      final a2 = find.byKey(const ValueKey('world-map-stage:A2'));
      await _tapMap(tester, a2);
      expect(find.text('ผ่านด่านก่อนหน้าเพื่อปลดล็อกด่านนี้'), findsOneWidget);
      expect(find.byType(VocabularyAssessmentScreen), findsNothing);

      final assessmentEntry = find.byKey(
        const ValueKey('world-map-assessment'),
      );
      await _tapMap(tester, find.text('กิจกรรมถัดไป'), scrollDelta: -150);
      await tester.pumpAndSettle();
      await _tapMap(tester, assessmentEntry, scrollDelta: -150);
      final start = find.byKey(const ValueKey('assessment-start'));
      await _waitFor(tester, start);
      await _tapMap(tester, start);
      await _waitFor(tester, find.text('bread'));
      await tester.runAsync(() async {
        final owner = fixture.ownerId;
        var run = (await assessment.load(expectedOwnerId: owner)).active!;
        for (final band in [AssessmentLevel.a1, AssessmentLevel.b1]) {
          final questions = run.items.indexed
              .where((item) => item.$2.level == band)
              .take(4);
          for (final (index, item) in questions) {
            run = await assessment.change(
              owner,
              run,
              JumpToAssessmentItem(index),
            );
            run = await assessment.change(
              owner,
              run,
              ChooseAssessmentAnswer(index, item.correctIndex),
            );
          }
        }
        await assessment.change(owner, run, const SubmitVocabularyAssessment());
      });
      await _returnToMap(tester);
      await _tapMap(tester, a2);
      await _waitFor(tester, start);
      await tester.pumpAndSettle();
      await _returnToMap(tester);
      final b1 = find.byKey(const ValueKey('world-map-stage:B1'));
      await _tapMap(tester, b1);
      expect(find.byType(VocabularyAssessmentScreen), findsNothing);

      final chest = find.byKey(const ValueKey('world-map-chest-node'));
      final chestFace = find.byKey(const ValueKey('world-map-face:chest'));
      final b2Face = find.byKey(const ValueKey('world-map-face:B2'));
      final c1Face = find.byKey(const ValueKey('world-map-face:C1'));
      final trail = tester.state<ScrollableState>(find.byType(Scrollable).last);
      Offset trailCenter(Finder marker) =>
          tester.getCenter(marker) + Offset(0, trail.position.pixels);
      await tester.scrollUntilVisible(b2Face, 160);
      final b2Center = trailCenter(b2Face);
      await tester.scrollUntilVisible(chestFace, 160);
      final chestSegment = find.byKey(const ValueKey('world-map-segment:4'));
      expect(tester.widget<CustomPaint>(chestSegment).painter, isNotNull);
      expect(
        find.descendant(of: chestSegment, matching: chestFace),
        findsOneWidget,
      );
      final chestCenter = trailCenter(chestFace);
      expect(tester.getSize(chestFace).shortestSide, greaterThanOrEqualTo(48));
      await tester.scrollUntilVisible(c1Face, 160);
      final c1Center = trailCenter(c1Face);
      expect(chestCenter.dx, closeTo(180, 1));
      expect(b2Center.dx, greaterThan(chestCenter.dx));
      expect(c1Center.dx, lessThan(chestCenter.dx));
      expect(b2Center.dy, lessThan(chestCenter.dy));
      expect(c1Center.dy, greaterThan(chestCenter.dy));
      expect(find.text('เปิดหีบ · รับ 50 XP'), findsNothing);
      await _tapMap(tester, chest, scrollDelta: -160);

      final claim = find.text('เปิดหีบ · รับ 50 XP');
      await _tapMap(tester, claim);
      if (claim.hitTestable().evaluate().isNotEmpty) await tester.tap(claim);
      await _waitFor(tester, find.text('เปิดหีบแล้ว · ได้รับ 50 XP'));
      var verified = false;
      final stored = () async {
        final receipt = await database
            .select(database.questClaimReceipts)
            .getSingle();
        final wallet = await fixture.rewards.load();
        return (receipt: receipt, balance: wallet.balance);
      }().whenComplete(() => verified = true);
      stored.ignore();
      for (var frame = 0; frame < 80 && !verified; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(verified, isTrue, reason: 'The receipt and wallet read completed');
      final (:receipt, :balance) = await stored;
      expect(receipt.ownerId, fixture.ownerId);
      expect(receipt.xpAmount, 50);
      expect(balance, 5);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(
        () => database.close().timeout(const Duration(seconds: 5)),
      );
    }
  });
}

Future<void> _returnToMap(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(find.byType(VocabularyAssessmentScreen), findsNothing);
  final map = find.byType(LearningWorldMapScreen);
  final scrollable = find.descendant(
    of: map,
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(
    find.text('กิจกรรมถัดไป'),
    -170,
    scrollable: scrollable,
  );
  await _waitFor(tester, find.text('ผ่าน 1 จาก 6 ด่าน'));
  await tester.pumpAndSettle();
}

Future<void> _tapMap(
  WidgetTester tester,
  Finder finder, {
  double scrollDelta = 170,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      scrollDelta,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder.hitTestable());
  await tester.pump();
}

Future<void> _waitFor(WidgetTester tester, Finder target) async {
  for (var frame = 0; frame < 80; frame++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (target.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(target, findsOneWidget);
}

final class _GuestSession extends Fake implements GuestSessionService {}
