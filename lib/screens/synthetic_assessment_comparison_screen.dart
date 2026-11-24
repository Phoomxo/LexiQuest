import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/export/data/file_selector_export_store.dart';
import '../features/export/domain/export_contracts.dart';
import '../features/research/domain/synthetic_assessment_comparison.dart';
import '../navigation/app_routes.dart';
import '../services/brahmawong_research_analytics_service.dart';
import '../widgets/adaptive_content_pane.dart';

class SyntheticAssessmentComparisonScreen extends StatelessWidget {
  const SyntheticAssessmentComparisonScreen({
    super.key,
    this.exportStore = const FileSelectorExportStore(),
  });

  final ExportArtifactStore exportStore;

  @override
  Widget build(BuildContext context) {
    final comparison = SyntheticAssessmentComparison.example;
    final questionCount = comparison.answers.length;
    return _assessmentPage(context, 'ก่อนและหลังฝึก', [
      const Text('ข้อมูลสมมติ · ชุดคำเดียวกัน'),
      const SizedBox(height: 12),
      Card(
        child: Column(
          children: [
            ListTile(
              title: const Text('ก่อนฝึก'),
              trailing: Text('${comparison.beforeCorrect} / $questionCount'),
            ),
            ListTile(
              title: const Text('หลังฝึก'),
              trailing: Text('${comparison.afterCorrect} / $questionCount'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Text('ตัวเลขนี้อธิบายคำตอบของผู้เรียนสมมติในสองรอบ'),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () {
          if (ModalRoute.isCurrentOf(context) != true) return;
          AppNavigator.pushPage<void>(
            context,
            AppPage<void>(
              name: 'research/synthetic-assessment/answers',
              builder: (context) => _assessmentPage(context, 'เทียบคำตอบรายคำ', [
                Text(
                  'ตัวอย่างคู่ฝึก 01 · ชุดการเดินทาง ฉบับ ${comparison.pins.formRevision}',
                ),
                const SizedBox(height: 12),
                for (final answer in comparison.answers)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${answer.item.word} · เลือกความหมาย',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text('ก่อนฝึก ตอบว่า${answer.before}'),
                          Text('หลังฝึก ตอบว่า${answer.after}'),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                const Text('คำตอบตัวอย่างสร้างจากข้อมูลสมมติ'),
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('กลับไปดูผลเปรียบเทียบ'),
                ),
              ]),
            ),
          );
        },
        child: const Text('ดูคำตอบที่ใช้เปรียบเทียบ'),
      ),
      OutlinedButton(
        onPressed: () {
          if (ModalRoute.isCurrentOf(context) != true) return;
          AppNavigator.pushPage<void>(
            context,
            AppPage<void>(
              name: 'research/synthetic-efficiency',
              builder: (_) => _SyntheticEfficiencyScreen(store: exportStore),
            ),
          );
        },
        child: const Text('ดูตัวอย่างรายงาน E1/E2'),
      ),
      TextButton(
        onPressed: () => Navigator.maybePop(context),
        child: const Text('กลับไปดูตัวเลือกงานวิจัย'),
      ),
    ]);
  }
}

class _SyntheticEfficiencyScreen extends StatefulWidget {
  const _SyntheticEfficiencyScreen({required this.store});

  final ExportArtifactStore store;

  @override
  State<_SyntheticEfficiencyScreen> createState() =>
      _SyntheticEfficiencyScreenState();
}

class _SyntheticEfficiencyScreenState
    extends State<_SyntheticEfficiencyScreen> {
  ExportCancellation? _saving;
  String? _saveStatus;

  Future<void> _save() async {
    if (_saving != null || ModalRoute.isCurrentOf(context) != true) return;
    final cancellation = ExportCancellation();
    setState(() {
      _saving = cancellation;
      _saveStatus = null;
    });

    String status;
    try {
      await BrahmawongResearchAnalyticsService.saveSyntheticExample(
        store: widget.store,
        cancellation: cancellation,
        generatedAtUtc: DateTime.now().toUtc(),
      );
      status = 'บันทึกไฟล์ CSV ตัวอย่างแล้ว';
    } on ExportException catch (error) {
      status = switch (error.code) {
        ExportFailureCode.cancelled => 'ยกเลิกการบันทึกไฟล์',
        ExportFailureCode.permissionDenied => 'เขียนไฟล์ไปยังตำแหน่งนี้ไม่ได้',
        ExportFailureCode.insufficientSpace => 'พื้นที่จัดเก็บไม่เพียงพอ',
        _ => 'บันทึกไฟล์ไม่สำเร็จ ลองอีกครั้งได้',
      };
    } catch (_) {
      status = 'บันทึกไฟล์ไม่สำเร็จ ลองอีกครั้งได้';
    }
    if (!mounted) return;
    setState(() {
      _saving = null;
      _saveStatus = status;
    });
  }

  @override
  void dispose() {
    _saving?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = BrahmawongResearchAnalyticsService.syntheticExample;
    final learners = BrahmawongResearchAnalyticsService.exampleLearnerCount;
    const processMaximum =
        BrahmawongResearchAnalyticsService.exampleProcessMaximum;
    const postMaximum = BrahmawongResearchAnalyticsService.examplePostMaximum;
    return _assessmentPage(context, 'รายงานตัวอย่าง E1/E2', [
      Text('ข้อมูลสมมติจากผู้เรียน $learners คน'),
      const SizedBox(height: 12),
      Card(
        child: Column(
          children: [
            ListTile(
              title: Text(
                'E1 ระหว่างฝึก ${report.e1ProcessEfficiency.toStringAsFixed(2)}%',
              ),
              subtitle: Text(
                'คะแนนเต็มคนละ ${processMaximum.toStringAsFixed(0)}',
              ),
            ),
            ListTile(
              title: Text(
                'E2 หลังฝึก ${report.e2ProductEfficiency.toStringAsFixed(2)}%',
              ),
              subtitle: Text('คะแนนเต็มคนละ ${postMaximum.toStringAsFixed(0)}'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Text('เกณฑ์อ้างอิง 80/80 และค่าเผื่อ 2.5 จุดร้อยละ'),
      Text(
        report.satisfies8080Standard
            ? 'คะแนนตัวอย่างถึงเกณฑ์ 80/80'
            : 'คะแนนตัวอย่างต่ำกว่าเกณฑ์ 80/80',
      ),
      const SizedBox(height: 8),
      const Text('รายงานนี้ใช้สาธิตวิธีคำนวณและรูปแบบไฟล์'),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _saving == null ? _save : null,
        icon: const Icon(Icons.download_outlined),
        label: Text(
          _saving == null ? 'บันทึก CSV ข้อมูลสมมติ' : 'กำลังบันทึกไฟล์',
        ),
      ),
      if (_saveStatus case final status?)
        Semantics(liveRegion: true, child: Text(status)),
      TextButton(
        onPressed: () => Navigator.maybePop(context),
        child: const Text('กลับไปดูผลเปรียบเทียบ'),
      ),
    ]);
  }
}

Widget _assessmentPage(
  BuildContext context,
  String title,
  List<Widget> items,
) => Scaffold(
  appBar: AppBar(
    toolbarHeight: M3Theme.appBarToolbarHeight(context),
    title: M3Theme.appBarTitle(context, title),
  ),
  body: SafeArea(
    child: AdaptiveContentPane(
      maxWidth: AdaptiveContentPane.formMaxWidth,
      child: ListView(padding: const EdgeInsets.all(16), children: items),
    ),
  ),
);
