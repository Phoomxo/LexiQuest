import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/features/learning/data/drift_learning_repository.dart';
import 'package:vocab_learning_app/features/learning/domain/learning_models.dart';
import 'package:vocab_learning_app/features/learning/domain/srs_recall_snapshot.dart';
import 'package:vocab_learning_app/features/rewards/data/drift_reward_repository.dart';
import 'package:vocab_learning_app/features/rewards/data/feline_review_credits.dart';
import 'package:vocab_learning_app/features/sync/data/drift_sync_store.dart';
import 'package:vocab_learning_app/features/sync/domain/sync_entity.dart';
import 'package:vocab_learning_app/features/sync/domain/sync_result.dart';

final _time = DateTime.utc(2026, 11, 24, 9);
const _firstOwner = 'owner-a';
const _secondOwner = 'owner-b';
const _card = (spelling: 'station', meaning: 'สถานี', partOfSpeech: 'noun');

void main() {
  late AppDatabase database;
  late DriftLearningRepository learning;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    learning = DriftLearningRepository(database);
    await _seedOwner(database, _firstOwner);
    await _seedOwner(database, _secondOwner);
  });
  tearDown(() => database.close());

  test('counts new correct review coins once for the credited owner', () async {
    for (final activity in ['srsReview', 'dueMatching', 'quiz']) {
      await _start(learning, _firstOwner, activity);
    }
    final old = _answer('old', 'srsReview', snapshot: _card);
    await database
        .into(database.answerAttempts)
        .insert(
          AnswerAttemptsCompanion.insert(
            id: old.id,
            ownerId: old.ownerId,
            sessionId: old.sessionId,
            wordId: old.wordId,
            promptMode: old.promptMode,
            isCorrect: old.isCorrect,
            responseTimeMs: Value(old.responseTimeMs),
            attemptNumber: old.attemptNumber,
            occurredAtUtcMs: _time.millisecondsSinceEpoch,
            answerEvidenceJson: Value(encodeSrsRecallSnapshot(_card)),
          ),
        );
    final current = _answer('current', 'srsReview', snapshot: _card);
    final matching = _answer('match', 'dueMatching');
    final wrong = _answer('wrong', 'dueMatching', correct: false);
    final quiz = _answer('quiz', 'quiz');
    final noSnapshot = _answer('no-snapshot', 'srsReview');
    expect((await learning.recordAnswer(old)).inserted, isFalse);
    expect(await loadFelineReviewCredits(database, _firstOwner), 0);
    for (final answer in [current, matching, wrong, quiz, noSnapshot]) {
      expect((await learning.recordAnswer(answer)).inserted, isTrue);
    }
    expect((await learning.recordAnswer(current)).inserted, isFalse);

    final rewards = DriftRewardRepository(database);
    await rewards.projections.rebuild(_firstOwner);
    expect((await rewards.load(_firstOwner)).balance, 5);
    expect(await loadFelineReviewCredits(database, _firstOwner), 2);
    expect(await loadFelineReviewCredits(database, _secondOwner), 0);
    expect(
      (await database.select(database.felineProgressEvents).get()).map(
        (row) => row.id,
      ),
      unorderedEquals(['feline-review:current', 'feline-review:match']),
    );
    expect(
      (await database.select(database.outboxOperations).get()).map(
        (row) => row.entityType,
      ),
      isNot(contains('felineProgressEvent')),
    );
  });

  test(
    'pulled correct answers earn their normal coin without local merit',
    () async {
      await _start(learning, _firstOwner, 'dueMatching');
      final entity = SyncEntity(
        collection: SyncCollection.attempts,
        entityId: 'remote-correct',
        revision: 1,
        isDeleted: false,
        payloadVersion: 1,
        clientUpdatedAtUtc: _time,
        serverUpdatedAtUtc: _time,
        payload: {
          'sessionId': _sessionId(_firstOwner, 'dueMatching'),
          'wordId': 'word-$_firstOwner',
          'promptMode': 'meaningChoice',
          'isCorrect': true,
          'responseTimeMs': 100,
          'attemptNumber': 1,
          'occurredAtUtcMs': _time.millisecondsSinceEpoch,
          'providerProvenance': null,
        },
      );
      await DriftSyncStore(database).applyPullPage(
        ownerId: _firstOwner,
        collection: SyncCollection.attempts,
        page: PullPage(
          changes: [entity],
          nextCursor: SyncCursor(
            serverUpdatedAtUtc: _time,
            documentId: entity.entityId,
          ),
          hasMore: false,
        ),
      );

      expect(
        await database.select(database.felineProgressEvents).get(),
        isEmpty,
      );
      expect(
        (await DriftRewardRepository(database).load(_firstOwner)).balance,
        1,
      );
      expect(await loadFelineReviewCredits(database, _firstOwner), 0);
    },
  );

  test(
    'failed marker insert rolls back the answer and retry counts once',
    () async {
      await _start(learning, _firstOwner, 'dueMatching');
      final answer = _answer('retry', 'dueMatching');
      await database.customStatement('''
      CREATE TEMP TRIGGER fail_synthetic_review
      BEFORE INSERT ON feline_progress_events
      BEGIN
        SELECT RAISE(ABORT, 'synthetic write failure');
      END
    ''');
      await expectLater(learning.recordAnswer(answer), throwsException);
      expect(await database.select(database.answerAttempts).get(), isEmpty);
      expect(
        await database.select(database.felineProgressEvents).get(),
        isEmpty,
      );
      expect(await database.select(database.rewardTransactions).get(), isEmpty);

      await database.customStatement('DROP TRIGGER fail_synthetic_review');
      expect((await learning.recordAnswer(answer)).inserted, isTrue);
      expect((await learning.recordAnswer(answer)).inserted, isFalse);
      expect(await loadFelineReviewCredits(database, _firstOwner), 1);
    },
  );
}

String _sessionId(String ownerId, String activity) =>
    'session-$ownerId-$activity';

Future<void> _start(
  DriftLearningRepository learning,
  String ownerId,
  String activity,
) => learning.startSession(
  LearningSessionDraft(
    id: _sessionId(ownerId, activity),
    ownerId: ownerId,
    activityType: activity,
    startedAtUtc: _time,
    appVersion: 'test',
    buildId: 'test',
  ),
);

RecordAnswerCommand _answer(
  String id,
  String activity, {
  bool correct = true,
  SrsRecallSnapshot? snapshot,
}) => RecordAnswerCommand(
  id: id,
  ownerId: _firstOwner,
  sessionId: _sessionId(_firstOwner, activity),
  wordId: 'word-$_firstOwner',
  promptMode: activity == 'srsReview' ? 'srsRecall' : 'meaningChoice',
  isCorrect: correct,
  responseTimeMs: 100,
  attemptNumber: 1,
  occurredAtUtc: _time,
  srsRecallSnapshot: snapshot,
);

Future<void> _seedOwner(AppDatabase database, String ownerId) async {
  await database
      .into(database.localOwners)
      .insert(LocalOwnersCompanion.insert(id: ownerId, createdAtUtcMs: 1));
  await database
      .into(database.vocabularyCategories)
      .insert(
        VocabularyCategoriesCompanion.insert(
          id: 'category-$ownerId',
          ownerId: ownerId,
          name: 'Synthetic',
          normalizedName: 'synthetic',
          createdAtUtcMs: 1,
          updatedAtUtcMs: 1,
        ),
      );
  await database
      .into(database.vocabularyWords)
      .insert(
        VocabularyWordsCompanion.insert(
          id: 'word-$ownerId',
          ownerId: ownerId,
          categoryId: 'category-$ownerId',
          spelling: _card.spelling,
          normalizedSpelling: _card.spelling,
          meaning: _card.meaning,
          normalizedMeaning: _card.meaning,
          partOfSpeech: _card.partOfSpeech,
          createdAtUtcMs: 1,
          updatedAtUtcMs: 1,
        ),
      );
}
