import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';

/// One native editable for IME, selection and accessibility, backed by cells
/// spaced at the same advance as its monospace letters.
class SpellingTileField extends StatelessWidget {
  const SpellingTileField({
    super.key,
    required this.cellKeyPrefix,
    this.readOnly = false,
    required this.controller,
    required this.length,
    required this.onSubmit,
    required this.onChange,
  });
  final String cellKeyPrefix;
  final bool readOnly;
  final TextEditingController controller;
  final int length;
  final VoidCallback onSubmit;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final scaler = MediaQuery.textScalerOf(context);
      const style = TextStyle(
        fontFamily: 'monospace',
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: M3Theme.primary,
      );
      final measure = TextPainter(
        text: const TextSpan(text: 'M', style: style),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
      )..layout();
      final glyph = measure.width;
      measure.dispose();
      final cellWidth = length > 0 ? bounds.maxWidth / length : 0.0;
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final showCells =
              cellWidth >= glyph + 4 && value.text.length <= length;
          return Semantics(
            label: 'สะกดคำตอบ $length ตัวอักษร',
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (showCells)
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          for (var i = 0; i < length; i++)
                            Expanded(
                              child: Container(
                                key: ValueKey('$cellKeyPrefix-$i'),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: i < value.text.length
                                      ? const Color(0xFFEEF2FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: i == value.selection.extentOffset
                                        ? M3Theme.primary
                                        : M3Theme.border,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                TextField(
                  controller: controller,
                  readOnly: readOnly,
                  textDirection: TextDirection.ltr,
                  style: style.copyWith(
                    letterSpacing: showCells ? cellWidth - glyph : 0,
                  ),
                  maxLength: maxSpellingLength,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => onSubmit(),
                  onChanged: onChange,
                  decoration: InputDecoration(
                    filled: !showCells,
                    counterText: '',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: showCells
                        ? InputBorder.none
                        : const OutlineInputBorder(),
                    enabledBorder: showCells ? InputBorder.none : null,
                    focusedBorder: showCells ? InputBorder.none : null,
                    constraints: const BoxConstraints(minHeight: 48),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
