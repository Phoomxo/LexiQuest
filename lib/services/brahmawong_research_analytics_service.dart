import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../features/export/domain/export_contracts.dart';

class BrahmawongReport {
  final double e1ProcessEfficiency;
  final double e2ProductEfficiency;
  final bool satisfies8080Standard;
  final bool meetsToleranceAdjustedMinimum;
  final double cohensDEffectSize;
  final String effectSizeInterpretation;

  const BrahmawongReport({
    required this.e1ProcessEfficiency,
    required this.e2ProductEfficiency,
    required this.satisfies8080Standard,
    this.meetsToleranceAdjustedMinimum = false,
    required this.cohensDEffectSize,
    required this.effectSizeInterpretation,
  });
}

/// Calculates E1/E2 and descriptive effect size from aligned score series.
class BrahmawongResearchAnalyticsService {
  const BrahmawongResearchAnalyticsService();

  static const minimumPercent = 80.0;
  static const tolerancePercentagePoints = 2.5;

  static const _exampleProcessScores = [8.0, 9.0, 7.0];
  static const _examplePostScores = [4.0, 5.0, 4.0];
  static final exampleLearnerCount = _exampleProcessScores.length;
  static const exampleProcessMaximum = 10.0;
  static const examplePostMaximum = 5.0;

  static final syntheticExample = evaluateEfficiency(
    processQuizScores: _exampleProcessScores,
    maxProcessScore: exampleProcessMaximum,
    postTestScores: _examplePostScores,
    maxPostTestScore: examplePostMaximum,
    preTestScores: const [],
  );

  /// Calculates E1 (process efficiency) and E2 (product efficiency)
  /// E1 = (Total Quiz Scores / Total Max Process Score) * 100
  /// E2 = (Total Post-test Scores / Total Max Product Score) * 100
  static BrahmawongReport evaluateEfficiency({
    required List<double> processQuizScores,
    required double maxProcessScore,
    required List<double> postTestScores,
    required double maxPostTestScore,
    required List<double> preTestScores,
  }) {
    if (processQuizScores.isEmpty ||
        processQuizScores.length != postTestScores.length ||
        !_validScores(processQuizScores, maxProcessScore) ||
        !_validScores(postTestScores, maxPostTestScore)) {
      return const BrahmawongReport(
        e1ProcessEfficiency: 0,
        e2ProductEfficiency: 0,
        satisfies8080Standard: false,
        cohensDEffectSize: 0,
        effectSizeInterpretation: 'Insufficient data',
      );
    }

    final avgProcess =
        processQuizScores.reduce((a, b) => a + b) / processQuizScores.length;
    final e1 = (avgProcess / maxProcessScore) * 100;

    final avgPost =
        postTestScores.reduce((a, b) => a + b) / postTestScores.length;
    final e2 = (avgPost / maxPostTestScore) * 100;

    final toleranceMinimum = minimumPercent - tolerancePercentagePoints;

    final effectAvailable =
        preTestScores.length >= 2 &&
        preTestScores.length == postTestScores.length &&
        _validScores(preTestScores, maxPostTestScore);
    final cohensD = effectAvailable
        ? _calculateCohensD(preTestScores, postTestScores)
        : 0.0;
    final String interpretation;
    if (!effectAvailable) {
      interpretation = 'Insufficient data';
    } else if (cohensD.abs() >= 0.8) {
      interpretation = 'Large (สูง)';
    } else if (cohensD.abs() >= 0.5) {
      interpretation = 'Medium / Moderate (ปานกลาง)';
    } else {
      interpretation = 'Small (น้อย)';
    }

    return BrahmawongReport(
      e1ProcessEfficiency: double.parse(e1.toStringAsFixed(2)),
      e2ProductEfficiency: double.parse(e2.toStringAsFixed(2)),
      satisfies8080Standard: e1 >= minimumPercent && e2 >= minimumPercent,
      meetsToleranceAdjustedMinimum:
          e1 >= toleranceMinimum && e2 >= toleranceMinimum,
      cohensDEffectSize: double.parse(cohensD.toStringAsFixed(2)),
      effectSizeInterpretation: interpretation,
    );
  }

  /// Saves a fixed demonstration dataset through the device's document picker.
  ///
  /// No caller-supplied scores, owner identifiers or study responses enter this
  /// path. Participant exports use the research authorization flow.
  static Future<ExportSaveResult> saveSyntheticExample({
    required ExportArtifactStore store,
    required ExportCancellation cancellation,
    required DateTime generatedAtUtc,
  }) {
    cancellation.throwIfCancelled();
    final report = syntheticExample;
    final toleranceMinimum = minimumPercent - tolerancePercentagePoints;
    final rows = [
      'data_classification,metric,learner_count,total_score,maximum_per_learner,'
          'efficiency_percent,minimum_percent,tolerance_minimum_percent,'
          'meets_minimum,meets_tolerance_minimum',
      for (final (metric, scores, maximum, percent) in [
        (
          'E1',
          _exampleProcessScores,
          exampleProcessMaximum,
          report.e1ProcessEfficiency,
        ),
        (
          'E2',
          _examplePostScores,
          examplePostMaximum,
          report.e2ProductEfficiency,
        ),
      ])
        [
          'synthetic',
          metric,
          scores.length,
          scores.reduce((sum, score) => sum + score).toStringAsFixed(2),
          maximum.toStringAsFixed(2),
          percent.toStringAsFixed(2),
          minimumPercent.toStringAsFixed(2),
          toleranceMinimum.toStringAsFixed(2),
          percent >= minimumPercent,
          percent >= toleranceMinimum,
        ].join(','),
    ];
    return store.save(
      ExportArtifact(
        format: ExportFormat.csv,
        suggestedFileName: 'lexiquest-synthetic-e1-e2.csv',
        mimeType: 'text/csv',
        bytes: Uint8List.fromList(utf8.encode('${rows.join('\r\n')}\r\n')),
        recordCount: rows.length - 1,
        schemaVersion: 1,
        algorithmVersion: 1,
        generatedAtUtc: generatedAtUtc.toUtc(),
        timeZone: 'UTC',
        exclusions: const ['ownerIdentifiers', 'individualResponses'],
      ),
      cancellation: cancellation,
      revalidateBeforeWrite: () async => cancellation.throwIfCancelled(),
    );
  }

  static bool _validScores(List<double> scores, double maximum) =>
      maximum.isFinite &&
      maximum > 0 &&
      scores.every((score) => score.isFinite && score >= 0 && score <= maximum);

  static double _calculateCohensD(
    List<double> preScores,
    List<double> postScores,
  ) {
    if (preScores.isEmpty || postScores.isEmpty) return 0.0;

    final meanPre = preScores.reduce((a, b) => a + b) / preScores.length;
    final meanPost = postScores.reduce((a, b) => a + b) / postScores.length;

    final varPre =
        preScores.map((x) => pow(x - meanPre, 2)).reduce((a, b) => a + b) /
        (preScores.length > 1 ? preScores.length - 1 : 1);
    final varPost =
        postScores.map((x) => pow(x - meanPost, 2)).reduce((a, b) => a + b) /
        (postScores.length > 1 ? postScores.length - 1 : 1);

    final pooledSd = sqrt((varPre + varPost) / 2);
    if (pooledSd == 0) return 0.0;

    return (meanPost - meanPre) / pooledSd;
  }
}
