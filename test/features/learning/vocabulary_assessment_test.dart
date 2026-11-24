import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/features/learning/application/vocabulary_assessment_use_cases.dart';
import 'package:vocab_learning_app/features/learning/data/drift_vocabulary_assessment_repository.dart';
import 'package:vocab_learning_app/features/learning/domain/vocabulary_assessment.dart';
import 'package:vocab_learning_app/runtime/app_build_info.dart';

void main() {
  test(
    'authored 30-item assessment uses each band weight and scores skips',
    () {
      const items = vocabularyAssessmentV1;
      expect(items, hasLength(30));
      for (final level in AssessmentLevel.values) {
        expect(items.where((item) => item.level == level), hasLength(5));
      }
      for (final item in items) {
        expect(item.options.toSet(), hasLength(4), reason: item.word);
        expect(item.correctIndex, inInclusiveRange(0, 3), reason: item.word);
      }
      final allAnswers = items.map((item) => item.correctIndex).toList();
      final all = VocabularyAssessmentResult.score(items, allAnswers);
      expect(all.weightedScore, 105);
      expect(all.maxWeightedScore, 105);
      expect(all.suggestedReview, isNull);

      final answers = List<int?>.filled(items.length, null);
      answers.first = items.first.correctIndex;
      answers.last = items.last.correctIndex;
      answers[1] = (items[1].correctIndex + 1) % 4;
      final sparse = VocabularyAssessmentResult.score(items, answers);
      expect(sparse.weightedScore, 7);
      expect(sparse.correct, 2);
      expect(sparse.unanswered, 27);
      expect(sparse.suggestedReview, AssessmentLevel.a1);
    },
  );

  test(
    'answers, timer and submitted history survive a database reopen',
    () async {
      final root = await Directory(
        'build/assessment-test',
      ).create(recursive: true);
      final fixture = await root.createTemp('reopen-');
      final file = File('${fixture.path}${Platform.pathSeparator}database.db');
      var database = AppDatabase(NativeDatabase(file));
      var sequence = 0;
      var now = DateTime.utc(2026, 11, 24, 8);
      VocabularyAssessmentUseCases useCases() => VocabularyAssessmentUseCases(
        repository: DriftVocabularyAssessmentRepository(database, _build),
        now: () => now,
        createId: () => 'round-${++sequence}',
      );
      addTearDown(() async {
        await database.close();
        if (await file.exists()) await file.delete();
        if (await fixture.exists()) await fixture.delete();
      });
      await _addOwner(database, 'owner-a');
      final initial = await useCases().start('owner-a');
      final first = await useCases().change(
        'owner-a',
        initial,
        const ChooseAssessmentAnswer(0, 1),
      );
      final jumped = await useCases().change(
        'owner-a',
        first,
        const JumpToAssessmentItem(29),
      );
      await expectLater(
        useCases().change('owner-a', first, const JumpToAssessmentItem(12)),
        throwsStateError,
      );
      expect(jumped.currentIndex, 29);

      await database.close();
      database = AppDatabase(NativeDatabase(file));
      now = now.add(const Duration(minutes: 3, seconds: 7));
      final reopened = (await useCases().load()).active!;
      expect(reopened.id, initial.id);
      expect(reopened.answers.first, 1);
      expect(reopened.currentIndex, 29);
      expect(reopened.elapsedAt(now), const Duration(minutes: 3, seconds: 7));
      expect((await useCases().start('owner-a')).id, reopened.id);
      final last = await useCases().change(
        'owner-a',
        reopened,
        const ChooseAssessmentAnswer(29, 0),
      );
      final submitted = await useCases().change(
        'owner-a',
        last,
        const SubmitVocabularyAssessment(),
      );
      expect(submitted.result.weightedScore, 7);
      await database.close();
      database = AppDatabase(NativeDatabase(file));
      now = now.add(const Duration(days: 1));
      final history = await useCases().load();
      expect(history.active, isNull);
      final report = history.completed.single;
      expect(report.id, submitted.id);
      expect(report.result.weightedScore, 7);
      expect(report.elapsedAt(now), const Duration(minutes: 3, seconds: 7));
      expect(await database.select(database.answerAttempts).get(), isEmpty);
      expect(await database.select(database.srsStates).get(), isEmpty);
      expect(await database.select(database.eventsV2).get(), isEmpty);
      expect(await database.select(database.outboxOperations).get(), isEmpty);
    },
  );

  test('assessment history and writes are isolated across owners', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await _addOwner(database, 'owner-a');
    final assessment = VocabularyAssessmentUseCases(
      repository: DriftVocabularyAssessmentRepository(database, _build),
      now: () => DateTime.utc(2026, 11, 24),
      createId: () => 'isolated',
    );
    final round = await assessment.start('owner-a');
    await assessment.change(
      'owner-a',
      round,
      const SubmitVocabularyAssessment(),
    );
    await database.customUpdate(
      "UPDATE local_owners SET is_active = 0 WHERE id = 'owner-a'",
    );
    await _addOwner(database, 'owner-b');
    final history = await assessment.load();
    expect(history.ownerId, 'owner-b');
    expect(history.completed, isEmpty);
    expect(history.active, isNull);
    await expectLater(
      assessment.load(expectedOwnerId: 'owner-a'),
      throwsStateError,
    );
    await expectLater(assessment.loadEarnedLevels('owner-a'), throwsStateError);
    await expectLater(assessment.start('owner-a'), throwsStateError);
    await expectLater(
      assessment.change('owner-a', round, const JumpToAssessmentItem(1)),
      throwsStateError,
    );
    await expectLater(
      assessment.change('owner-b', round, const JumpToAssessmentItem(1)),
      throwsStateError,
    );
    expect(
      await database.select(database.learningSessions).get(),
      hasLength(1),
    );
  });

  test(
    'an earned band survives retakes beyond the visible history window',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await _addOwner(database, 'owner-a');
      var now = DateTime.utc(2026, 11, 24);
      var sequence = 0;
      final assessment = VocabularyAssessmentUseCases(
        repository: DriftVocabularyAssessmentRepository(database, _build),
        now: () => now,
        createId: () => 'retake-${++sequence}',
      );
      var first = await assessment.start('owner-a');
      for (var index = 0; index < 4; index++) {
        final item = first.items[index];
        expect(item.level, AssessmentLevel.a1);
        first = await assessment.change(
          'owner-a',
          first,
          JumpToAssessmentItem(index),
        );
        first = await assessment.change(
          'owner-a',
          first,
          ChooseAssessmentAnswer(index, item.correctIndex),
        );
      }
      await assessment.change(
        'owner-a',
        first,
        const SubmitVocabularyAssessment(),
      );
      for (var index = 0; index < 31; index++) {
        now = now.add(const Duration(minutes: 1));
        final retake = await assessment.start('owner-a');
        await assessment.change(
          'owner-a',
          retake,
          const SubmitVocabularyAssessment(),
        );
      }
      var active = await assessment.start('owner-a');
      final a2Items = active.items.indexed
          .where((item) => item.$2.level == AssessmentLevel.a2)
          .take(4);
      for (final (index, item) in a2Items) {
        active = await assessment.change(
          'owner-a',
          active,
          JumpToAssessmentItem(index),
        );
        active = await assessment.change(
          'owner-a',
          active,
          ChooseAssessmentAnswer(index, item.correctIndex),
        );
      }
      final visible = (await assessment.load()).completed;
      expect(visible, hasLength(20));
      expect(visible.map((run) => run.id), isNot(contains(first.id)));
      expect(await assessment.loadEarnedLevels('owner-a'), {
        AssessmentLevel.a1,
      });
    },
  );
}

const _build = AppBuildInfo(version: 'test', buildId: 'test');

Future<void> _addOwner(AppDatabase database, String id) async {
  await database
      .into(database.localOwners)
      .insert(LocalOwnersCompanion.insert(id: id, createdAtUtcMs: 1));
}
