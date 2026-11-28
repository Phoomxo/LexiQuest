import 'package:flutter/material.dart';
import '../config/lexiquest_design_system.dart';
import '../config/m3_theme.dart';
import 'tactile_3d_button.dart';

/// Collocation pair model for [LexiFeedbackSheet].
class LexiCollocationPill {
  const LexiCollocationPill({
    required this.phrase,
    required this.note,
    this.isCorrect = true,
  });

  final String phrase;
  final String note;
  final bool isCorrect;
}

/// Compatibility alias
typedef AstraCollocationPill = LexiCollocationPill;

/// LexiCoach Neural Feedback Bottom Sheet.
/// Provides instantaneous pedagogical analysis, step-by-step insight container,
/// collocation comparison matrix, and a physical 3D button to proceed.
class LexiFeedbackSheet extends StatelessWidget {
  const LexiFeedbackSheet({
    super.key,
    required this.isCorrect,
    required this.targetWord,
    required this.headline,
    required this.explanation,
    required this.onContinue,
    this.bulletPoints = const [],
    this.collocations = const [],
    this.actionLabel = 'ลุยข้อถัดไป',
  }) : _embedded = false,
       onOpenClinic = null,
       showInlineExplanation = true;

  /// Inline after a committed miss so dismissing or reviewing the explanation
  /// never advances the exercise or submits the answer twice.
  const LexiFeedbackSheet.diagnosis({
    super.key,
    required this.targetWord,
    required this.explanation,
    required this.collocations,
    this.showInlineExplanation = true,
    this.onOpenClinic,
  }) : headline = 'วิเคราะห์คำตอบ',
       bulletPoints = const [],
       isCorrect = false,
       actionLabel = '',
       onContinue = null,
       _embedded = true;

  final bool isCorrect;
  final String targetWord;
  final String headline;
  final String explanation;
  final VoidCallback? onContinue;
  final VoidCallback? onOpenClinic;
  final bool _embedded;
  final bool showInlineExplanation;
  final List<String> bulletPoints;
  final List<LexiCollocationPill> collocations;
  final String actionLabel;

  /// Compatibility alias
  static const showAstra = show;

  /// Helper to present this sheet using standard Flutter modal sheet.
  static Future<T?> show<T>({
    required BuildContext context,
    required bool isCorrect,
    required String targetWord,
    required String headline,
    required String explanation,
    required VoidCallback onContinue,
    List<String> bulletPoints = const [],
    List<LexiCollocationPill> collocations = const [],
    String actionLabel = 'ลุยข้อถัดไป',
  }) {
    if (isCorrect) {
      LQHaptics.medium();
    } else {
      LQHaptics.error();
    }

    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LexiFeedbackSheet(
        isCorrect: isCorrect,
        targetWord: targetWord,
        headline: headline,
        explanation: explanation,
        onContinue: onContinue,
        bulletPoints: bulletPoints,
        collocations: collocations,
        actionLabel: actionLabel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage((context) {
    if (_embedded) return _CommittedDiagnosis(sheet: this);
    final statusColor = isCorrect ? M3Theme.mastery : M3Theme.error;
    return Material(
      color: M3Theme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Icon(
                  isCorrect ? Icons.check_circle_outline : Icons.error_outline,
                  color: statusColor,
                  size: 32,
                ),
              ),
              const SizedBox(height: 8),
              Text(headline, style: Theme.of(context).textTheme.titleLarge),
              Text(
                targetWord,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(explanation),
              for (final point in bulletPoints)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('• $point'),
                ),
              if (collocations.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in collocations)
                      Chip(
                        backgroundColor:
                            (item.isCorrect ? M3Theme.mastery : M3Theme.error)
                                .withValues(alpha: .08),
                        label: Text('${item.phrase} · ${item.note}'),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Tactile3DButton(text: actionLabel, onPressed: onContinue),
            ],
          ),
        ),
      ),
    );
  });
}

/// Backwards compatibility alias
typedef AstraFeedbackSheet = LexiFeedbackSheet;

class _CommittedDiagnosis extends StatefulWidget {
  const _CommittedDiagnosis({required this.sheet});
  final LexiFeedbackSheet sheet;

  @override
  State<_CommittedDiagnosis> createState() => _CommittedDiagnosisState();
}

class _CommittedDiagnosisState extends State<_CommittedDiagnosis> {
  ModalBottomSheetRoute<bool>? _route;

  @override
  void dispose() {
    final route = _route;
    if (route != null) {
      // An owner change can remove the answer behind an open sheet.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  Future<void> _open() async {
    if (_route != null) return;
    final sheet = widget.sheet;
    final navigator = Navigator.of(context);
    final route = ModalBottomSheetRoute<bool>(
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      backgroundColor: M3Theme.background,
      isScrollControlled: true,
      useSafeArea: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Center(
                child: SizedBox(width: 36, child: Divider(thickness: 4)),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: M3Theme.error.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.close,
                            color: M3Theme.error,
                            size: 18,
                          ),
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'ตอบไม่ถูกต้อง',
                            style: TextStyle(
                              color: M3Theme.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${sheet.headline} · ${sheet.targetWord}',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) {
                  final usePair =
                      bounds.maxWidth >=
                      MediaQuery.textScalerOf(context).scale(250);
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in [
                        ...sheet.collocations.where((i) => !i.isCorrect),
                        ...sheet.collocations.where((i) => i.isCorrect),
                      ])
                        Container(
                          width: usePair
                              ? (bounds.maxWidth - 8) / 2
                              : bounds.maxWidth,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color:
                                (item.isCorrect
                                        ? M3Theme.mastery
                                        : M3Theme.error)
                                    .withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                item.isCorrect ? Icons.check : Icons.close,
                                color: item.isCorrect
                                    ? M3Theme.mastery
                                    : M3Theme.error,
                              ),
                              Text(
                                item.note,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Text(
                                item.phrase,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              _DiagnosisNotes(sheet: sheet),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  const minimumSize = Size(0, 48);
                  const padding = EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  );
                  final resume = FilledButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    style: FilledButton.styleFrom(
                      minimumSize: minimumSize,
                      padding: padding,
                    ),
                    child: const Text(
                      'กลับไปฝึกต่อ',
                      textAlign: TextAlign.center,
                    ),
                  );
                  if (sheet.onOpenClinic == null) return resume;

                  final clinic = OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext, true),
                    style: OutlinedButton.styleFrom(
                      minimumSize: minimumSize,
                      padding: padding,
                    ),
                    child: const Text(
                      'ส่งเข้าคลินิกซ่อม',
                      textAlign: TextAlign.center,
                    ),
                  );
                  if (constraints.maxWidth >= 260 &&
                      MediaQuery.textScalerOf(context).scale(1) < 1.6) {
                    return Row(
                      children: [
                        Expanded(child: clinic),
                        const SizedBox(width: 8),
                        Expanded(child: resume),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [clinic, const SizedBox(height: 8), resume],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    _route = route;
    try {
      final openClinic = await navigator.push(route);
      if (openClinic == true && mounted) sheet.onOpenClinic?.call();
    } finally {
      _route = null;
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    color: M3Theme.background,
    child: ListTile(
      leading: const Icon(Icons.compare_arrows, color: M3Theme.error),
      title: Text('${widget.sheet.headline} · ${widget.sheet.targetWord}'),
      subtitle: widget.sheet.showInlineExplanation
          ? Text(widget.sheet.explanation)
          : null,
      trailing: const Icon(Icons.expand_less),
      onTap: _open,
    ),
  );
}

class _DiagnosisNotes extends StatelessWidget {
  const _DiagnosisNotes({required this.sheet});
  final LexiFeedbackSheet sheet;

  @override
  Widget build(BuildContext context) {
    final word = sheet.targetWord.toLowerCase();
    final sensible = word == 'sensible';
    final sensitive = word == 'sensitive';
    final falseFriends =
        (sensible || sensitive) &&
        sheet.collocations
            .where((item) => !item.isCorrect)
            .any(
              (item) => item.phrase.toLowerCase().startsWith(
                sensible ? 'sensitive' : 'sensible',
              ),
            );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3CA),
        border: Border.all(color: M3Theme.momentum.withValues(alpha: .6)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'วิเคราะห์จุดสับสน (L1 Trap)',
            style: TextStyle(
              color: M3Theme.momentumInk,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(sheet.explanation),
          if (falseFriends)
            const Text(
              'sensible หมายถึงมีเหตุผล ส่วน sensitive หมายถึงอ่อนไหว',
            ),
          const SizedBox(height: 8),
          Text(
            falseFriends
                ? 'วิธีจำ (Mnemonic) · sensible decision / sensitive skin'
                : 'วิธีจำ (Mnemonic) · ลองเชื่อมคำ ${sheet.targetWord} กับประโยคที่คุณใช้จริง',
          ),
          if (sensible || sensitive)
            Text('IPA · ${sensible ? '/ˈsen.sə.bəl/' : '/ˈsen.sə.tɪv/'}')
          else
            const Text('IPA · ยังไม่มีข้อมูลการออกเสียงสำหรับคำนี้'),
        ],
      ),
    );
  }
}
