import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/services/brahmawong_research_analytics_service.dart';

void main() {
  test('evaluateEfficiency handles empty scores safely', () {
    final report = BrahmawongResearchAnalyticsService.evaluateEfficiency(
      processQuizScores: [],
      maxProcessScore: 10,
      postTestScores: [],
      maxPostTestScore: 10,
      preTestScores: [],
    );

    expect(report.e1ProcessEfficiency, 0);
    expect(report.satisfies8080Standard, isFalse);
  });

  test('evaluateEfficiency calculates E1/E2 80/80 and Cohen d correctly', () {
    final report = BrahmawongResearchAnalyticsService.evaluateEfficiency(
      processQuizScores: [8, 9, 9, 8, 10],
      maxProcessScore: 10,
      postTestScores: [9, 8, 9, 10, 9],
      maxPostTestScore: 10,
      preTestScores: [4, 5, 4, 3, 5],
    );

    expect(report.e1ProcessEfficiency, 88.0);
    expect(report.e2ProductEfficiency, 90.0);
    expect(report.satisfies8080Standard, isTrue);
    expect(report.cohensDEffectSize > 1.0, isTrue);
    expect(report.effectSizeInterpretation, contains('Large'));
  });

  test('keeps the 80/80 criterion and its tolerance distinct', () {
    final report = BrahmawongResearchAnalyticsService.evaluateEfficiency(
      processQuizScores: [7.75, 7.75],
      maxProcessScore: 10,
      postTestScores: [9.5, 9.5],
      maxPostTestScore: 10,
      preTestScores: const [],
    );

    expect(report.e1ProcessEfficiency, 77.5);
    expect(report.e2ProductEfficiency, 95);
    expect(report.satisfies8080Standard, isFalse);
    expect(report.meetsToleranceAdjustedMinimum, isTrue);
    expect(report.effectSizeInterpretation, 'Insufficient data');
  });

  test('rejects unequal sample counts and impossible score ranges', () {
    for (final processScores in [
      [7.0],
      [-1.0, 8.0],
      [11.0, 8.0],
      [double.nan, 8.0],
    ]) {
      final report = BrahmawongResearchAnalyticsService.evaluateEfficiency(
        processQuizScores: processScores,
        maxProcessScore: 10,
        postTestScores: [9, 9],
        maxPostTestScore: 10,
        preTestScores: const [],
      );

      expect(report.effectSizeInterpretation, 'Insufficient data');
      expect(report.satisfies8080Standard, isFalse);
      expect(report.meetsToleranceAdjustedMinimum, isFalse);
    }
  });
}
