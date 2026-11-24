import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../data/local/app_database.dart';
import '../../../runtime/app_build_info.dart';
import '../application/vocabulary_assessment_use_cases.dart';
import '../domain/vocabulary_assessment.dart';

final class DriftVocabularyAssessmentRepository
    implements VocabularyAssessmentRepository {
  const DriftVocabularyAssessmentRepository(this.database, this.buildInfo);

  static const _activityType = 'assessment';
  static const _idPrefix = 'vocabulary-assessment:';
  static const _active = 'active';
  static const _completed = 'completed';

  final AppDatabase database;
  final AppBuildInfo buildInfo;

  @override
  Future<VocabularyAssessmentHistory> load({String? expectedOwnerId}) =>
      database.transaction(() async {
        final ownerId = await _requireOwner(expectedOwnerId);
        final active = await _activeRow(ownerId);
        final completed =
            await (_selectRuns(ownerId, _completed)
                  ..orderBy([
                    (row) => OrderingTerm.desc(row.endedAtUtcMs),
                    (row) => OrderingTerm.desc(row.id),
                  ])
                  ..limit(20))
                .get();
        return (
          ownerId: ownerId,
          active: active == null ? null : _decodeRun(active),
          completed: List<VocabularyAssessmentRun>.unmodifiable(
            completed.map(_decodeRun),
          ),
        );
      });

  @override
  Future<Set<AssessmentLevel>> loadEarnedLevels({
    required String expectedOwnerId,
  }) => database.transaction(() async {
    final ownerId = await _requireOwner(expectedOwnerId);
    final earned = <AssessmentLevel>{};
    const pageSize = 30;
    for (var offset = 0; ; offset += pageSize) {
      final page =
          await (_selectRuns(ownerId, _completed)
                ..orderBy([
                  (row) => OrderingTerm.desc(row.endedAtUtcMs),
                  (row) => OrderingTerm.desc(row.id),
                ])
                ..limit(pageSize, offset: offset))
              .get();
      for (final row in page) {
        try {
          final result = _decodeRun(row).result;
          earned.addAll(AssessmentLevel.values.where(result.passes));
        } on FormatException {
          // Invalid saved evidence cannot unlock a stage.
        }
      }
      if (page.length < pageSize ||
          earned.length == AssessmentLevel.values.length) {
        return Set.unmodifiable(earned);
      }
    }
  });

  @override
  Future<VocabularyAssessmentRun> start({
    required String expectedOwnerId,
    required String id,
    required DateTime now,
  }) => database.transaction(() async {
    final ownerId = await _requireOwner(expectedOwnerId);
    final active = await _activeRow(ownerId);
    if (active != null) return _decodeRun(active);

    final run = VocabularyAssessmentRun(
      id: '$_idPrefix$id',
      startedAt: now,
      finishedAt: null,
      items: vocabularyAssessmentV1,
      answers: List<int?>.unmodifiable(
        List<int?>.filled(vocabularyAssessmentV1.length, null),
      ),
      currentIndex: 0,
      revision: 0,
    );
    await database
        .into(database.learningSessions)
        .insert(
          LearningSessionsCompanion.insert(
            id: run.id,
            ownerId: ownerId,
            activityType: _activityType,
            state: _active,
            startedAtUtcMs: now.millisecondsSinceEpoch,
            appVersion: buildInfo.version,
            buildId: buildInfo.buildId,
            continuationJson: Value(_encodeRun(run)),
          ),
        );
    return run;
  });

  @override
  Future<VocabularyAssessmentRun> change({
    required String expectedOwnerId,
    required String id,
    required int expectedRevision,
    required VocabularyAssessmentAction action,
    required DateTime now,
  }) => database.transaction(() async {
    final ownerId = await _requireOwner(expectedOwnerId);
    final existing = await _selectRuns(
      ownerId,
      _active,
      id: id,
    ).getSingleOrNull();
    if (existing == null) throw StateError('Assessment is no longer active.');
    final run = _decodeRun(existing);
    if (run.revision != expectedRevision) {
      throw StateError('Assessment changed since opening.');
    }

    final answers = run.answers.toList();
    var currentIndex = run.currentIndex;
    DateTime? finishedAt;
    switch (action) {
      case ChooseAssessmentAnswer(:final itemIndex, :final optionIndex):
        if (itemIndex != currentIndex) {
          throw StateError('Assessment item changed since opening.');
        }
        RangeError.checkValidIndex(optionIndex, run.items[itemIndex].options);
        answers[itemIndex] = optionIndex;
      case JumpToAssessmentItem(:final index):
        RangeError.checkValidIndex(index, run.items);
        currentIndex = index;
      case SubmitVocabularyAssessment():
        finishedAt = now.isBefore(run.startedAt) ? run.startedAt : now;
    }

    final updated = VocabularyAssessmentRun(
      id: run.id,
      startedAt: run.startedAt,
      finishedAt: finishedAt,
      items: run.items,
      answers: List.unmodifiable(answers),
      currentIndex: currentIndex,
      revision: run.revision + 1,
    );
    final result = finishedAt == null ? null : updated.result;
    final affected =
        await (database.update(database.learningSessions)..where(
              (row) =>
                  row.id.equals(id) &
                  row.ownerId.equals(ownerId) &
                  row.state.equals(_active) &
                  row.continuationJson.equals(existing.continuationJson!),
            ))
            .write(
              LearningSessionsCompanion(
                continuationJson: Value(_encodeRun(updated)),
                state: Value(finishedAt == null ? _active : _completed),
                endedAtUtcMs: Value(finishedAt?.millisecondsSinceEpoch),
                correctCount: Value(result?.correct ?? 0),
                wrongCount: Value(
                  result == null ? 0 : updated.answeredCount - result.correct,
                ),
                score: Value(
                  result == null
                      ? null
                      : (result.weightedScore * 100 / result.maxWeightedScore)
                            .round(),
                ),
              ),
            );
    if (affected != 1) throw StateError('Assessment changed before saving.');
    return updated;
  });

  SimpleSelectStatement<$LearningSessionsTable, LearningSession> _selectRuns(
    String ownerId,
    String state, {
    String? id,
  }) => database.select(database.learningSessions)
    ..where(
      (row) =>
          row.ownerId.equals(ownerId) &
          row.id.like('$_idPrefix%') &
          (id == null ? const Constant(true) : row.id.equals(id)) &
          row.activityType.equals(_activityType) &
          row.state.equals(state) &
          row.questionPlanJson.isNull() &
          row.legacyEvidenceDisposition.isNull(),
    );

  Future<LearningSession?> _activeRow(String ownerId) =>
      (_selectRuns(ownerId, _active)
            ..orderBy([
              (row) => OrderingTerm.desc(row.startedAtUtcMs),
              (row) => OrderingTerm.desc(row.id),
            ])
            ..limit(1))
          .getSingleOrNull();

  Future<String> _requireOwner([String? expectedOwnerId]) async {
    final owners =
        await (database.select(database.localOwners)
              ..where((row) => row.isActive.equals(true))
              ..limit(2))
            .get();
    if (owners.length != 1 ||
        (expectedOwnerId != null && owners.single.id != expectedOwnerId)) {
      throw StateError('The active assessment owner changed.');
    }
    return owners.single.id;
  }

  static String _encodeRun(VocabularyAssessmentRun run) => jsonEncode({
    'catalogVersion': 1,
    'answers': run.answers,
    'currentIndex': run.currentIndex,
    'revision': run.revision,
  });

  static VocabularyAssessmentRun _decodeRun(LearningSession row) {
    final json = jsonDecode(row.continuationJson ?? 'null');
    if (json
        case {
          'catalogVersion': 1,
          'answers': List<Object?> answers,
          'currentIndex': int index,
          'revision': int revision,
        }
        when answers.length == vocabularyAssessmentV1.length &&
            index >= 0 &&
            index < vocabularyAssessmentV1.length &&
            revision >= 0) {
      for (final (position, answer) in answers.indexed) {
        if (answer != null &&
            (answer is! int ||
                answer < 0 ||
                answer >= vocabularyAssessmentV1[position].options.length)) {
          throw const FormatException('Invalid saved assessment answer.');
        }
      }
      final finished = row.endedAtUtcMs;
      if ((row.state == _completed) != (finished != null) ||
          (finished != null && finished < row.startedAtUtcMs)) {
        throw const FormatException('Invalid assessment completion time.');
      }
      return VocabularyAssessmentRun(
        id: row.id,
        startedAt: DateTime.fromMillisecondsSinceEpoch(
          row.startedAtUtcMs,
          isUtc: true,
        ),
        finishedAt: finished == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(finished, isUtc: true),
        items: vocabularyAssessmentV1,
        answers: List<int?>.unmodifiable(answers.cast<int?>()),
        currentIndex: index,
        revision: revision,
      );
    }
    throw const FormatException('Invalid saved assessment state.');
  }
}
