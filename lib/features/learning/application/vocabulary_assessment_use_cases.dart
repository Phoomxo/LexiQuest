import '../domain/vocabulary_assessment.dart';

typedef VocabularyAssessmentHistory = ({
  String ownerId,
  VocabularyAssessmentRun? active,
  List<VocabularyAssessmentRun> completed,
});

abstract interface class VocabularyAssessmentRepository {
  Future<VocabularyAssessmentHistory> load({String? expectedOwnerId});

  Future<Set<AssessmentLevel>> loadEarnedLevels({
    required String expectedOwnerId,
  });

  Future<VocabularyAssessmentRun> start({
    required String expectedOwnerId,
    required String id,
    required DateTime now,
  });

  Future<VocabularyAssessmentRun> change({
    required String expectedOwnerId,
    required String id,
    required int expectedRevision,
    required VocabularyAssessmentAction action,
    required DateTime now,
  });
}

final class VocabularyAssessmentUseCases {
  const VocabularyAssessmentUseCases({
    required this.repository,
    required this.now,
    required this.createId,
  });

  final VocabularyAssessmentRepository repository;
  final DateTime Function() now;
  final String Function() createId;

  Future<VocabularyAssessmentHistory> load({String? expectedOwnerId}) =>
      repository.load(expectedOwnerId: expectedOwnerId);

  Future<Set<AssessmentLevel>> loadEarnedLevels(String ownerId) =>
      repository.loadEarnedLevels(expectedOwnerId: ownerId);

  Future<VocabularyAssessmentRun> start(String ownerId) => repository.start(
    expectedOwnerId: ownerId,
    id: createId(),
    now: now().toUtc(),
  );

  Future<VocabularyAssessmentRun> change(
    String ownerId,
    VocabularyAssessmentRun run,
    VocabularyAssessmentAction action,
  ) => repository.change(
    expectedOwnerId: ownerId,
    id: run.id,
    expectedRevision: run.revision,
    action: action,
    now: now().toUtc(),
  );
}
