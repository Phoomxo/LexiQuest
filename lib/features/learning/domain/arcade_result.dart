enum ArcadeGame {
  bossSpelling('arcadeBossSpelling'),
  crossword('arcadeCrossword'),
  dictation('dictationPractice'),
  dictationWithHelp('dictationPracticeWithHelp');

  const ArcadeGame(this.activityType);
  final String activityType;

  static bool owns(String activityType) =>
      values.any((game) => game.activityType == activityType);
}

/// Completion records describe practice, including play with hints. They do
/// not establish independent recall, a quiz score, or a claim for rewards.
typedef ArcadeResult = ({
  ArcadeGame game,
  String attemptId,
  int solved,
  int total,
  DateTime completedAtUtc,
});

abstract interface class ArcadeResultRepository {
  Future<ArcadeResult?> readLatestArcadeResult({
    required String ownerId,
    required ArcadeGame game,
    String? attemptPrefix,
  });

  Future<ArcadeResult> saveArcadeResult({
    required String ownerId,
    required ArcadeResult result,
    required String appVersion,
    required String buildId,
  });
}
