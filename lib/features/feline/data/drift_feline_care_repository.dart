import 'package:drift/drift.dart';

import '../../../data/local/app_database.dart';
import '../../rewards/data/feline_review_credits.dart';
import '../domain/feline_care.dart';

final class DriftFelineCareRepository implements FelineCareRepository {
  const DriftFelineCareRepository(this.database);

  final AppDatabase database;

  @override
  Future<FelineCareProgress> load({
    required String expectedOwnerId,
    required DateTime nowUtc,
  }) => database.transaction(() async {
    _requireUtc(nowUtc);
    await _requireOwner(expectedOwnerId);
    return _progress(expectedOwnerId, nowUtc);
  });

  @override
  Future<FelineCareResult> recordCare({
    required String expectedOwnerId,
    required FelineCareActivity activity,
    required String operationId,
    required DateTime nowUtc,
  }) => database.transaction(() async {
    _requireUtc(nowUtc);
    await _requireOwner(expectedOwnerId);
    if (!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(operationId)) {
      throw ArgumentError.value(operationId, 'operationId');
    }

    final events = database.felineProgressEvents;
    final id = 'feline-care:$operationId';
    final existing = await (database.select(
      events,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (existing != null) {
      if (existing.ownerId != expectedOwnerId ||
          existing.kind != activity.name) {
        throw StateError(
          'Care operation already recorded with different evidence',
        );
      }
      return (
        progress: await _progress(expectedOwnerId, nowUtc),
        recorded: true,
      );
    }

    final latest =
        await (database.select(events)
              ..where(
                (row) =>
                    row.ownerId.equals(expectedOwnerId) &
                    row.kind.equals(activity.name),
              )
              ..orderBy([(row) => OrderingTerm.desc(row.occurredAtUtcMs)])
              ..limit(1))
            .getSingleOrNull();
    final atMs = nowUtc.millisecondsSinceEpoch;
    final canRecord =
        latest == null ||
        atMs - latest.occurredAtUtcMs >=
            FelineCareProgress.careInterval.inMilliseconds;
    if (canRecord) {
      await database
          .into(events)
          .insert(
            FelineProgressEventsCompanion.insert(
              id: id,
              ownerId: expectedOwnerId,
              kind: activity.name,
              occurredAtUtcMs: atMs,
            ),
          );
    }
    return (
      progress: await _progress(expectedOwnerId, nowUtc),
      recorded: canRecord,
    );
  });

  Future<void> _requireOwner(String ownerId) async {
    final owners =
        await (database.select(database.localOwners)
              ..where((row) => row.isActive.equals(true))
              ..limit(2))
            .get();
    if (owners.length != 1 || owners.single.id != ownerId) {
      throw const FelineCareOwnerChanged();
    }
  }

  Future<FelineCareProgress> _progress(String ownerId, DateTime nowUtc) async {
    final care = await database
        .customSelect(
          '''
      SELECT COUNT(*) AS care_actions,
        MAX(CASE WHEN kind = 'feed' THEN occurred_at_utc_ms END) AS last_fed,
        MAX(CASE WHEN kind = 'brush' THEN occurred_at_utc_ms END) AS last_brushed
      FROM feline_progress_events
      WHERE owner_id = ? AND kind IN ('feed', 'brush')
      ''',
          variables: [Variable<String>(ownerId)],
          readsFrom: {database.felineProgressEvents},
        )
        .getSingle();
    return FelineCareProgress(
      careActions: care.read<int>('care_actions'),
      qualifyingReviewCoins: await loadFelineReviewCredits(database, ownerId),
      asOfUtc: nowUtc,
      lastFedAtUtc: _readUtc(care, 'last_fed'),
      lastBrushedAtUtc: _readUtc(care, 'last_brushed'),
    );
  }

  static DateTime? _readUtc(QueryRow row, String key) {
    final milliseconds = row.readNullable<int>(key);
    return milliseconds == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
  }

  static void _requireUtc(DateTime nowUtc) {
    if (!nowUtc.isUtc || nowUtc.millisecondsSinceEpoch < 0) {
      throw ArgumentError.value(nowUtc, 'nowUtc', 'Expected nonnegative UTC');
    }
  }
}
