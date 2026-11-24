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
       showInlineExplanation = true;

  /// Inline after a committed miss so dismissing or reviewing the explanation
  /// never advances the exercise or submits the answer twice.
  const LexiFeedbackSheet.diagnosis({
    super.key,
    required this.targetWord,
    required this.explanation,
    required this.collocations,
    this.showInlineExplanation = true,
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
  Widget build(BuildContext context) {
    if (_embedded) {
      return _CommittedDiagnosis(sheet: this);
    }
    final bgColor = isCorrect ? LQColors.emeraldSurface : LQColors.roseSurface;
    final borderColor = isCorrect ? LQColors.neonEmerald : LQColors.coralRose;
    final btnGradient = isCorrect
        ? LQColors.emeraldKeycap
        : LQColors.roseKeycap;
    final btnBaseColor = isCorrect ? LQColors.emeraldDark : LQColors.roseDark;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: LQRounds.roundedSheet,
        border: Border(top: BorderSide(color: borderColor, width: 2.0)),
        boxShadow: [
          BoxShadow(
            color: borderColor.withValues(alpha: 0.25),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 14,
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Grabber Handle
          Center(
            child: Container(
              width: 56,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. Status Row with Badge Icon
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isCorrect ? LQColors.neonEmerald : LQColors.coralRose,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(
                    isCorrect ? Icons.check : Icons.close,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: LQTypography.title.copyWith(
                        color: isCorrect
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFDA4AF),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'LexiCoach · บทวิเคราะห์ความเข้าใจ',
                      style: LQTypography.caption.copyWith(
                        color: isCorrect
                            ? const Color(0xFFA7F3D0)
                            : const Color(0xFFFECDD3),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 3. AI Insight Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isCorrect ? LQColors.emeraldDark : LQColors.roseDark,
              borderRadius: LQRounds.roundedMd,
              border: Border.all(
                color: isCorrect
                    ? const Color(0xFF059669)
                    : const Color(0xFF9F1239),
                width: 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  explanation,
                  style: LQTypography.bodyEmphasis.copyWith(
                    color: Colors.white,
                    fontSize: 14,
                  ),
                ),
                if (bulletPoints.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final point in bulletPoints)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6.0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• ',
                            style: TextStyle(
                              color: isCorrect
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFFFDA4AF),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              point,
                              style: LQTypography.body.copyWith(
                                color: const Color(0xFFE2E8F0),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),

          // 4. Collocation Comparison Matrix (if provided)
          if (collocations.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final pill in collocations)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: pill.isCorrect
                          ? const Color(0xFF064E3B)
                          : const Color(0xFF451A03),
                      borderRadius: LQRounds.roundedSm,
                      border: Border.all(
                        color: pill.isCorrect
                            ? LQColors.neonEmerald
                            : LQColors.amberGold,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pill.phrase,
                          style: LQTypography.label.copyWith(
                            color: pill.isCorrect
                                ? const Color(0xFFA7F3D0)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '(${pill.note})',
                          style: LQTypography.caption.copyWith(
                            color: const Color(0xFF94A3B8),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),

          // 5. 3D Keycap Action Button
          Tactile3DButton(
            text: actionLabel,
            onPressed: onContinue,
            topGradient: btnGradient,
            baseColor: btnBaseColor,
            icon: const Icon(
              Icons.arrow_forward_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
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
  ModalBottomSheetRoute<void>? _route;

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
    final route = ModalBottomSheetRoute<void>(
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
              const Text(
                'ตอบไม่ถูกต้อง',
                style: TextStyle(
                  color: M3Theme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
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
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(sheet.explanation),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('กลับไปฝึกต่อ'),
              ),
            ],
          ),
        ),
      ),
    );
    _route = route;
    try {
      await navigator.push(route);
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
