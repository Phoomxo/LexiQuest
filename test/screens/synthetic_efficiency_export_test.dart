import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/features/export/domain/export_contracts.dart';
import 'package:vocab_learning_app/screens/synthetic_assessment_comparison_screen.dart';

void main() {
  testWidgets('saves only synthetic aggregate CSV from the sample report', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final store = _RecordingStore();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: SyntheticAssessmentComparisonScreen(exportStore: store),
      ),
    );

    await _tap(tester, 'ดูตัวอย่างรายงาน E1/E2');
    expect(find.text('ข้อมูลสมมติจากผู้เรียน 3 คน'), findsOneWidget);
    expect(find.text('E1 ระหว่างฝึก 80.00%'), findsOneWidget);
    expect(find.text('E2 หลังฝึก 86.67%'), findsOneWidget);
    await _tap(tester, 'บันทึก CSV ข้อมูลสมมติ');
    expect(find.text('กำลังบันทึกไฟล์'), findsOneWidget);
    expect(store.artifacts, hasLength(1));
    final artifact = store.artifacts.single;
    expect(artifact.suggestedFileName, 'lexiquest-synthetic-e1-e2.csv');
    expect(artifact.format, ExportFormat.csv);
    expect(artifact.recordCount, 2);
    final csv = utf8.decode(artifact.bytes);
    expect(const LineSplitter().convert(csv), [
      'data_classification,metric,learner_count,total_score,maximum_per_learner,'
          'efficiency_percent,minimum_percent,tolerance_minimum_percent,'
          'meets_minimum,meets_tolerance_minimum',
      'synthetic,E1,3,24.00,10.00,80.00,80.00,77.50,true,true',
      'synthetic,E2,3,13.00,5.00,86.67,80.00,77.50,true,true',
    ]);
    store.finish.complete();
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('บันทึกไฟล์ CSV ตัวอย่างแล้ว'));
    expect(find.text('บันทึกไฟล์ CSV ตัวอย่างแล้ว'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await _reveal(tester, target);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable),
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

class _RecordingStore implements ExportArtifactStore {
  final artifacts = <ExportArtifact>[];
  final finish = Completer<void>();

  @override
  Future<ExportSaveResult> save(
    ExportArtifact artifact, {
    required ExportCancellation cancellation,
    required ExportWriteRevalidator revalidateBeforeWrite,
  }) async {
    artifacts.add(artifact);
    await finish.future;
    await revalidateBeforeWrite();
    return ExportSaveResult(
      path: artifact.suggestedFileName,
      bytesWritten: artifact.bytes.length,
    );
  }
}
