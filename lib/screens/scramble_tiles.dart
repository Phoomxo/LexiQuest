import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/learning/domain/learning_models.dart';

class ScrambleTiles extends StatelessWidget {
  /// Uses the pinned question produced by `ScramblePromptPolicy` for this round.
  ScrambleTiles({
    super.key,
    required this.question,
    required List<int> order,
    this.onChanged,
    this.onCheck,
    this.showActions = true,
  }) : assert(question.kind.isScramble),
       assert(
         order.every(
           (index) => index >= 0 && index < question.scrambleTokens.length,
         ),
       ),
       assert(order.toSet().length == order.length),
       order = List.unmodifiable(order);

  final QuizQuestion question;
  final List<int> order;
  final ValueChanged<List<int>>? onChanged;
  final VoidCallback? onCheck;
  final bool showActions;

  void _change(Iterable<int> indices) {
    onChanged?.call(List.unmodifiable(indices));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = question.scrambleTokens;
    final isSentence = question.kind == QuizPromptKind.sentenceScramble;
    final selected = order.toSet();
    final canEdit = onChanged != null;
    final canUndo = canEdit && order.isNotEmpty;
    final complete = tokens.isNotEmpty && order.length == tokens.length;
    final theme = Theme.of(context);
    final tileStyle = FilledButton.styleFrom(
      minimumSize: const Size(48, 48),
      elevation: 2,
      backgroundColor: theme.colorScheme.surface,
      foregroundColor: theme.colorScheme.primary,
      side: BorderSide(color: theme.colorScheme.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      disabledForegroundColor: theme.colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
    final optionStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(48, 48),
      elevation: 2,
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      disabledForegroundColor: theme.colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
    final unit = isSentence ? 'คำ' : 'ตัวอักษร';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScrambleRack(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                children: [
                  Text('$unitที่เรียงไว้', style: theme.textTheme.titleSmall),
                  TextButton.icon(
                    onPressed: canUndo
                        ? () => _change(order.take(order.length - 1))
                        : null,
                    icon: const Icon(Icons.undo),
                    label: Text(
                      isSentence ? 'เอาคำล่าสุดออก' : 'เอาตัวล่าสุดออก',
                    ),
                  ),
                ],
              ),
              if (order.isEmpty)
                Text('เลือก$unitจากด้านล่าง')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (position, index) in order.indexed)
                      FilledButton.tonal(
                        key: ValueKey('scramble-selected-$index'),
                        style: tileStyle,
                        onPressed: canEdit
                            ? () => _change(
                                order.where((chosen) => chosen != index),
                              )
                            : null,
                        child: Text(
                          tokens[index],
                          semanticsLabel: canEdit
                              ? 'เอา$unit ${tokens[index]} ลำดับที่ ${position + 1} ออก'
                              : '$unit ${tokens[index]} ลำดับที่ ${position + 1}',
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (!complete) ...[
          const SizedBox(height: 12),
          Text('$unitที่เหลือ', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (index, token) in tokens.indexed)
                if (!selected.contains(index))
                  OutlinedButton(
                    key: ValueKey('scramble-token-$index'),
                    style: optionStyle,
                    onPressed: canEdit
                        ? () => _change([...order, index])
                        : null,
                    child: Text(
                      token,
                      semanticsLabel: 'เลือก$unit $token ชิ้นที่ ${index + 1}',
                    ),
                  ),
            ],
          ),
        ],
        if (isSentence)
          SentenceStructureHint(
            sentence: question.correctAnswer,
            targetWord: question.word,
          ),
        if (showActions) ...[
          const SizedBox(height: 16),
          ScrambleActions(
            onCheck: complete && canEdit ? onCheck : null,
            onReset: canUndo ? () => _change(const []) : null,
          ),
        ],
      ],
    );
  }
}

class ScrambleActions extends StatelessWidget {
  const ScrambleActions({super.key, this.onCheck, this.onReset});

  final VoidCallback? onCheck;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      FilledButton(
        onPressed: onCheck,
        style: FilledButton.styleFrom(
          backgroundColor: M3Theme.primary,
          minimumSize: const Size(48, 48),
        ),
        child: const Text('ตรวจคำตอบ'),
      ),
      TextButton(
        onPressed: onReset,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        child: const Text('เริ่มใหม่'),
      ),
    ],
  );
}

class ScrambleRack extends StatelessWidget {
  const ScrambleRack({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
    ),
    child: CustomPaint(
      foregroundPainter: const _RackOutline(),
      child: SizedBox(
        width: double.infinity,
        child: Padding(padding: const EdgeInsets.all(12), child: child),
      ),
    ),
  );
}

class _RackOutline extends CustomPainter {
  const _RackOutline();

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(16),
        ),
      );
    final paint = Paint()
      ..color = M3Theme.muted.withValues(alpha: .55)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    for (final metric in outline.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += 10) {
        canvas.drawPath(
          metric.extractPath(start, (start + 6).clamp(0, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RackOutline oldDelegate) => false;
}

class SentenceStructureHint extends StatelessWidget {
  const SentenceStructureHint({
    super.key,
    required this.sentence,
    this.targetWord,
  });

  final String sentence;
  final QuizWord? targetWord;

  @override
  Widget build(BuildContext context) {
    final words = sentence.trim().split(RegExp(r'\s+'));
    final lastMark = RegExp(r'[.?!]$').stringMatch(sentence.trim());
    final target = targetWord;
    final position = target == null
        ? -1
        : words.indexWhere(
            (word) =>
                word.replaceAll(RegExp(r'[^a-zA-Z]'), '').toLowerCase() ==
                target.spelling.toLowerCase(),
          );
    final hint = [
      'ประโยคนี้มี ${words.length} คำ',
      if (position >= 0 && target!.partOfSpeech.isNotEmpty)
        '${target.spelling} (${target.partOfSpeech}) อยู่ลำดับที่ ${position + 1}',
      if (lastMark != null) 'สังเกตชิ้นคำที่ลงท้ายด้วย $lastMark',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          'คำใบ้โครงสร้างประโยค\n$hint',
          style: const TextStyle(color: M3Theme.momentumInk),
        ),
      ),
    );
  }
}
