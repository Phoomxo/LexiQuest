import 'package:drift/drift.dart';

import '../../../data/local/app_database.dart';
import '../domain/reward_ledger.dart';
import 'drift_reward_projection_rebuilder.dart';

String felineReviewMarkerId(String answerId) => 'feline-review:$answerId';

bool isFelineReviewPractice(
  String activityType,
  String promptMode, {
  required bool hasSrsSnapshot,
}) => switch ((activityType, promptMode)) {
  ('srsReview', 'srsRecall') => hasSrsSnapshot,
  ('dueMatching', 'meaningChoice') => true,
  _ => false,
};

/// Counts applied coins earned by this owner through marked local reviews.
Future<int> loadFelineReviewCredits(AppDatabase database, String ownerId) =>
    database.transaction(() async {
      final events = database.felineProgressEvents;
      final attempts = database.answerAttempts;
      final sessions = database.learningSessions;
      final rows =
          await (database.select(events).join([
                innerJoin(
                  attempts,
                  attempts.id.equalsExp(events.referenceId) &
                      attempts.ownerId.equalsExp(events.ownerId),
                ),
                innerJoin(
                  sessions,
                  sessions.id.equalsExp(attempts.sessionId) &
                      sessions.ownerId.equalsExp(attempts.ownerId),
                ),
              ])..where(
                events.ownerId.equals(ownerId) &
                    events.kind.equals('review') &
                    attempts.isCorrect.equals(true) &
                    attempts.legacyEvidenceDisposition.isNull() &
                    sessions.legacyEvidenceDisposition.isNull(),
              ))
              .get();

      final eligible = <String, int>{};
      for (final row in rows) {
        final event = row.readTable(events);
        final attempt = row.readTable(attempts);
        final session = row.readTable(sessions);
        if (event.id == felineReviewMarkerId(attempt.id) &&
            event.occurredAtUtcMs == attempt.occurredAtUtcMs &&
            isFelineReviewPractice(
              session.activityType,
              attempt.promptMode,
              hasSrsSnapshot: attempt.answerEvidenceJson != null,
            )) {
          eligible[attempt.id] = event.occurredAtUtcMs;
        }
      }
      if (eligible.isEmpty) return 0;

      final ledger = await DriftRewardProjectionRebuilder(
        database,
      ).readLedger(ownerId);
      var earned = 0;
      for (final effect in ledger.effects) {
        final entry = effect.entry;
        if (entry.type == 'creditQuizCorrectV1' &&
            effect.status == RewardLedgerStatus.applied &&
            effect.effectiveAmount > 0 &&
            eligible[entry.sourceEventId] == entry.occurredAtUtcMs) {
          earned += effect.effectiveAmount;
        }
      }
      return earned;
    });
