import 'dart:async';

import 'package:flutter/material.dart';

import '../features/gemini/domain/gemini_contracts.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/registries/feature_registry.dart';

class BackendStatusCard extends StatelessWidget {
  const BackendStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppDependenciesScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();

    final cloud = switch ((scope.cloudSyncEnabled, scope.syncTrigger)) {
      (false, _) => 'ปิดในบิลด์นี้ · เรียนและบันทึกบนเครื่องได้',
      (true, null) => 'เปิดในบิลด์นี้ · บริการซิงก์ยังไม่พร้อม',
      (true, _) => 'เปิดในบิลด์นี้ · การซิงก์ขึ้นอยู่กับบัญชีและนโยบาย',
    };
    final geminiAvailable =
        scope.features.isVisible(Feature.aiTutor) &&
        scope.fieldFeatures.isVisible(FieldFeature.aiTutor);
    final tutor = geminiAvailable ? scope.geminiTutor : null;
    final endpoints = scope.config == null
        ? 'ยังไม่ได้ตั้งค่าปลายทางที่ใช้ได้ในบิลด์นี้'
        : 'ตั้งค่าปลายทางแล้ว · สถานะนี้แสดงเฉพาะการตั้งค่า';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'สถานะบริการ · Local-First',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 8),
            Text('Cloud Sync · $cloud'),
            if (tutor == null)
              const Text('Gemini BYOK · ยังไม่พร้อมใช้งาน')
            else
              _GeminiStatus(
                key: ValueKey((tutor, ModalRoute.isCurrentOf(context))),
                tutor: tutor,
              ),
            Text('AI / Voice endpoints · $endpoints'),
          ],
        ),
      ),
    );
  }
}

class _GeminiStatus extends StatefulWidget {
  const _GeminiStatus({super.key, required this.tutor});

  final GeminiTutorController tutor;

  @override
  State<_GeminiStatus> createState() => _GeminiStatusState();
}

class _GeminiStatusState extends State<_GeminiStatus> {
  late Future<GeminiSettingsStatus> _status;
  late final StreamSubscription<int> _invalidations;

  @override
  void initState() {
    super.initState();
    _status = widget.tutor.loadSettings();
    _invalidations = widget.tutor.invalidations.listen((_) {
      if (mounted) setState(() => _status = widget.tutor.loadSettings());
    });
  }

  @override
  void dispose() {
    unawaited(_invalidations.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<GeminiSettingsStatus>(
    future: _status,
    builder: (context, snapshot) {
      final status = switch (snapshot) {
        AsyncSnapshot(connectionState: ConnectionState.waiting) =>
          'กำลังตรวจสอบการตั้งค่า',
        AsyncSnapshot(data: GeminiSettingsStatus(hasKey: false)) =>
          'ยังไม่ได้เพิ่มคีย์',
        AsyncSnapshot(data: GeminiSettingsStatus(providerConsent: false)) =>
          'เก็บคีย์แล้ว · รอเปิดความยินยอม',
        AsyncSnapshot(data: GeminiSettingsStatus()) =>
          'ตั้งค่าคีย์และความยินยอมแล้ว',
        _ => 'อ่านการตั้งค่าไม่ได้',
      };
      return Text('Gemini BYOK · $status');
    },
  );
}
