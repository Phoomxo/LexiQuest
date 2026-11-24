part of 'drift_learning_repository.dart';

mixin _DriftArcadeResults implements ArcadeResultRepository {
  db.AppDatabase get database;
  Future<void> _requireActiveOwner(String ownerId);

  @override
  Future<ArcadeResult?> readLatestArcadeResult({
    required String ownerId,
    required ArcadeGame game,
    String? attemptPrefix,
  }) => database.transaction(() async {
    await _requireActiveOwner(ownerId);
    if (attemptPrefix != null &&
        !RegExp(r'^[a-f0-9]{64}-$').hasMatch(attemptPrefix)) {
      throw ArgumentError.value(attemptPrefix, 'attemptPrefix');
    }
    final table = database.learningSessions;
    final query = database.select(table)
      ..where(
        (row) =>
            row.ownerId.equals(ownerId) &
            row.activityType.equals(game.activityType) &
            row.state.equals('completed'),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.endedAtUtcMs),
        (row) => OrderingTerm.desc(row.id),
      ])
      ..limit(1);
    if (attemptPrefix != null) {
      query.where((row) => row.id.like('arcade:$attemptPrefix%'));
    }
    final row = await query.getSingleOrNull();
    return row == null ? null : _decodeArcade(row, game);
  });

  @override
  Future<ArcadeResult> saveArcadeResult({
    required String ownerId,
    required ArcadeResult result,
    required String appVersion,
    required String buildId,
  }) => database.transaction(() async {
    await _requireActiveOwner(ownerId);
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(result.attemptId) ||
        !result.completedAtUtc.isUtc ||
        result.completedAtUtc.millisecondsSinceEpoch < 0 ||
        result.total < 1 ||
        result.total > 64 ||
        result.solved != result.total ||
        appVersion.trim().isEmpty ||
        buildId.trim().isEmpty) {
      throw ArgumentError('Invalid completed arcade round');
    }
    final table = database.learningSessions;
    final id = 'arcade:${result.attemptId}';
    final time = result.completedAtUtc.millisecondsSinceEpoch;
    await database
        .into(table)
        .insert(
          db.LearningSessionsCompanion.insert(
            id: id,
            ownerId: ownerId,
            activityType: result.game.activityType,
            state: 'completed',
            startedAtUtcMs: time,
            endedAtUtcMs: Value(time),
            continuationJson: Value(
              jsonEncode({
                'v': 1,
                'solved': result.solved,
                'total': result.total,
              }),
            ),
            appVersion: appVersion,
            buildId: buildId,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    final row =
        await (database.select(table)
              ..where((r) => r.id.equals(id) & r.ownerId.equals(ownerId)))
            .getSingleOrNull();
    if (row == null || row.activityType != result.game.activityType) {
      throw StateError('Arcade round identity is unavailable');
    }
    final saved = _decodeArcade(row, result.game);
    if (saved.solved != result.solved || saved.total != result.total) {
      throw StateError('Arcade round already has a different result');
    }
    return saved;
  });

  ArcadeResult _decodeArcade(db.LearningSession row, ArcadeGame game) {
    final ended = row.endedAtUtcMs;
    final payload = row.continuationJson;
    if (ended != null &&
        ended >= 0 &&
        payload != null &&
        row.id.startsWith('arcade:') &&
        row.state == 'completed' &&
        row.questionPlanJson == null &&
        row.score == null &&
        row.correctCount == 0 &&
        row.wrongCount == 0 &&
        row.legacyEvidenceDisposition == null) {
      if (jsonDecode(payload) case {
        'v': 1,
        'solved': final int solved,
        'total': final int total,
      } when total > 0 && total <= 64 && solved == total) {
        return (
          game: game,
          attemptId: row.id.substring('arcade:'.length),
          solved: solved,
          total: total,
          completedAtUtc: DateTime.fromMillisecondsSinceEpoch(
            ended,
            isUtc: true,
          ),
        );
      }
    }
    throw const FormatException('Invalid stored arcade completion');
  }
}
