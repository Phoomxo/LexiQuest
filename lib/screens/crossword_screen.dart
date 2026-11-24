import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/m3_theme.dart';
import '../features/learning/domain/crossword_puzzle.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../features/vocabulary/domain/vocabulary_failure.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../widgets/adaptive_content_pane.dart';
import 'select_category_for_quiz.dart';

class CrosswordScreen extends StatefulWidget {
  const CrosswordScreen({super.key, this.vocabulary, this.expectedOwnerId});

  final VocabularyUseCases? vocabulary;
  final String? expectedOwnerId;

  @override
  State<CrosswordScreen> createState() => _CrosswordScreenState();
}

class _CrosswordScreenState extends State<CrosswordScreen> {
  static final _englishLetters = FilteringTextInputFormatter.allow(
    RegExp('[a-zA-Z]'),
  );
  static final _letterEdit = TextInputFormatter.withFunction((before, after) {
    final filtered = _englishLetters.formatEditUpdate(before, after);
    return filtered.text.isEmpty && after.text.isNotEmpty ? before : filtered;
  });

  final _puzzle = CrosswordPuzzle();
  final _contentScroll = ScrollController();
  final _letterInput = TextEditingController();
  final _letterFocus = FocusNode();
  final _inputAnchor = GlobalKey();
  bool _openingLibrary = false;
  bool _showSuggestions = false;
  String? _feedback;
  String? _libraryMessage;

  @override
  void dispose() {
    _contentScroll.dispose();
    _letterInput.dispose();
    _letterFocus.dispose();
    super.dispose();
  }

  void _select(VoidCallback select) {
    setState(() {
      select();
      _loadActiveLetter();
    });
    if (_inputAnchor.currentContext == null && _contentScroll.hasClients) {
      _contentScroll.jumpTo(_contentScroll.position.minScrollExtent);
    }
    _letterFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _inputAnchor.currentContext;
      if (anchor != null && ModalRoute.isCurrentOf(anchor) == true) {
        unawaited(
          Scrollable.ensureVisible(
            anchor,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ),
        );
      }
    });
    unawaited(HapticFeedback.selectionClick());
  }

  void _changeLetter(String input, {bool fromKeyboard = false}) {
    final changed = input.isEmpty ? _puzzle.erase() : _puzzle.enter(input);
    setState(() {
      if (changed) _feedback = null;
      _loadActiveLetter();
    });
    if (changed &&
        fromKeyboard &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      HapticFeedback.lightImpact().ignore();
    }
  }

  void _loadActiveLetter() {
    final letter = _puzzle.letterAt(_puzzle.activeCell) ?? '';
    _letterInput.value = TextEditingValue(
      text: letter,
      selection: TextSelection(baseOffset: 0, extentOffset: letter.length),
    );
  }

  void _check() {
    _letterFocus.unfocus();
    setState(() {
      _puzzle.check();
      final remaining = CrosswordPuzzle.travel.length - _puzzle.solved.length;
      _feedback = remaining == 0
          ? 'ไขปริศนาครบทุกคำแล้ว'
          : 'เหลืออีก $remaining คำ แตะช่องเพื่อเติมหรือแก้ตัวอักษร';
    });
  }

  Future<void> _saveWord(CrosswordClue word) async {
    final scope = AppDependenciesScope.maybeOf(context);
    final vocabulary = widget.vocabulary ?? scope?.vocabulary;
    final ownerId = widget.expectedOwnerId;
    if (_openingLibrary ||
        !_puzzle.isSolved(word) ||
        vocabulary == null ||
        ownerId == null ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }

    setState(() {
      _openingLibrary = true;
      _libraryMessage = null;
    });
    try {
      final owner = await vocabulary.owners.getOrCreateActiveOwner();
      if (!mounted ||
          !identical(scope, AppDependenciesScope.maybeOf(context)) ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      if (owner.id != ownerId) {
        setState(() => _libraryMessage = 'บัญชีเปลี่ยนแล้ว กรุณาเปิดเกมใหม่');
        return;
      }
      final message = await AppNavigator.pushPage<String>(
        context,
        AppPage<String>(
          name: 'learning/word-games/crossword/save',
          builder: (_) => SelectCategoryForQuiz(
            vocabulary: vocabulary,
            expectedOwnerId: ownerId,
            onSelect: (selector, category) async {
              bool isCurrent() =>
                  selector.mounted &&
                  identical(scope, AppDependenciesScope.maybeOf(selector)) &&
                  ModalRoute.isCurrentOf(selector) == true;

              if (!isCurrent() || category.ownerId != ownerId) return;
              final messenger = ScaffoldMessenger.of(selector);
              final navigator = Navigator.of(selector);
              String? savedMessage;
              try {
                await vocabulary.createWord(
                  CreateWordCommand(
                    categoryId: category.id,
                    spelling: word.answer.toLowerCase(),
                    meaning: word.meaning,
                    partOfSpeech: 'noun',
                  ),
                  expectedOwnerId: ownerId,
                );
                savedMessage = 'เก็บคำในคลังแล้ว';
              } on DuplicateVocabularyFailure {
                savedMessage = 'ชุดที่เลือกมีคำนี้แล้ว';
              } catch (_) {
                if (isCurrent() && messenger.mounted) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('เก็บคำไม่สำเร็จ ลองอีกครั้ง'),
                    ),
                  );
                }
              }
              if (savedMessage == null || !isCurrent()) return;
              try {
                final activeOwner = await vocabulary.owners
                    .getOrCreateActiveOwner();
                if (activeOwner.id == ownerId &&
                    isCurrent() &&
                    navigator.mounted) {
                  navigator.pop(savedMessage);
                }
              } catch (_) {
                if (isCurrent() && messenger.mounted) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('ตรวจบัญชีผู้เรียนไม่สำเร็จ')),
                  );
                }
              }
            },
          ),
        ),
      );
      if (mounted && message != null) {
        setState(() => _libraryMessage = message);
      }
    } catch (_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        setState(
          () => _libraryMessage = 'เปิดคลังคำศัพท์ไม่สำเร็จ ลองอีกครั้ง',
        );
      }
    } finally {
      if (mounted) setState(() => _openingLibrary = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave =
        widget.expectedOwnerId != null &&
        (widget.vocabulary ??
                AppDependenciesScope.maybeOf(context)?.vocabulary) !=
            null;
    final clue = _puzzle.activeClue;
    final suggestions = _puzzle.suggestions;
    final styles = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'ปริศนาอักษรไขว้'),
      ),
      body: SafeArea(
        child: AdaptiveContentPane(
          maxWidth: AdaptiveContentPane.formMaxWidth,
          child: ListView(
            key: const ValueKey('crossword-content'),
            controller: _contentScroll,
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
            children: [
              Text('การเดินทาง 5 × 5', style: styles.titleLarge),
              const SizedBox(height: 8),
              Text(
                '${clue.label}  ${clue.answer.length} ตัวอักษร',
                style: styles.titleMedium,
              ),
              Text(clue.hint),
              const SizedBox(height: 12),
              KeyedSubtree(
                key: _inputAnchor,
                child: TextField(
                  key: const ValueKey('crossword-letter-input'),
                  controller: _letterInput,
                  focusNode: _letterFocus,
                  keyboardType: TextInputType.text,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [_letterEdit],
                  decoration: InputDecoration(
                    labelText:
                        'ตัวอักษรช่อง ${_cellPosition(_puzzle.activeCell)}',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (input) =>
                      _changeLetter(input, fromKeyboard: true),
                  onSubmitted: (_) => _check(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _puzzle.hasLetters ? _check : null,
                    child: const Text('ตรวจตัวอักษร'),
                  ),
                  TextButton(
                    onPressed: _puzzle.letterAt(_puzzle.activeCell) == null
                        ? null
                        : () => _changeLetter(''),
                    child: const Text('ลบช่องที่เลือก'),
                  ),
                  if (suggestions.isNotEmpty)
                    TextButton(
                      onPressed: () =>
                          setState(() => _showSuggestions = !_showSuggestions),
                      child: Text(
                        _showSuggestions ? 'ซ่อนคำแนะนำ' : 'ดูคำแนะนำการสะกด',
                      ),
                    ),
                ],
              ),
              if (_showSuggestions && suggestions.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(suggestions.join('  /  ')),
                ),
              if (_feedback case final feedback?)
                Semantics(liveRegion: true, child: Text(feedback)),
              const SizedBox(height: 16),
              _CrosswordGrid(
                puzzle: _puzzle,
                onSelect: (cell) => _select(() => _puzzle.selectCell(cell)),
              ),
              const SizedBox(height: 16),
              Text(
                'ไขได้ ${_puzzle.solved.length} จาก ${CrosswordPuzzle.travel.length} คำ',
                style: styles.titleMedium,
              ),
              for (final word in CrosswordPuzzle.travel)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  selected: word == clue,
                  leading: Icon(
                    _puzzle.isSolved(word)
                        ? Icons.check_circle_outline
                        : Icons.directions_outlined,
                  ),
                  title: Text(word.label),
                  subtitle: Text(
                    _puzzle.isSolved(word)
                        ? '${word.answer}  ${word.meaning}'
                        : word.hint,
                  ),
                  onTap: () => _select(() => _puzzle.selectClue(word)),
                ),
              if (canSave)
                for (final word in _puzzle.solved)
                  OutlinedButton.icon(
                    onPressed: _openingLibrary ? null : () => _saveWord(word),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text('เก็บคำ ${word.answer}'),
                  ),
              if (_libraryMessage case final message?)
                Semantics(liveRegion: true, child: Text(message)),
            ],
          ),
        ),
      ),
    );
  }
}

String _cellPosition(int cell) =>
    'แถว ${cell ~/ CrosswordPuzzle.size + 1} หลัก ${cell % CrosswordPuzzle.size + 1}';

class _CrosswordGrid extends StatelessWidget {
  const _CrosswordGrid({required this.puzzle, required this.onSelect});

  final CrosswordPuzzle puzzle;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final letterStyle = Theme.of(context).textTheme.titleSmall;
    return Align(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: CrosswordPuzzle.size,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: CrosswordPuzzle.size * CrosswordPuzzle.size,
          itemBuilder: (context, cell) {
            if (puzzle.cluesAt(cell).isEmpty) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
              );
            }
            final letter = puzzle.letterAt(cell);
            final result = puzzle.resultAt(cell);
            final selected = cell == puzzle.activeCell;
            final foreground = switch (result) {
              true => colors.onTertiaryContainer,
              false => colors.onErrorContainer,
              null => colors.onSurface,
            };
            final background = switch (result) {
              true => colors.tertiaryContainer,
              false => colors.errorContainer,
              null =>
                puzzle.activeClue.cells.contains(cell)
                    ? colors.surfaceContainerHigh
                    : colors.surface,
            };
            final border = RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: selected ? colors.primary : colors.outline,
                width: selected ? 2 : 1,
              ),
            );
            final resultLabel = switch (result) {
              true => ' ถูก',
              false => ' ลองแก้',
              null => '',
            };
            return Semantics(
              button: true,
              selected: selected,
              label: '${_cellPosition(cell)} ${letter ?? 'ว่าง'}$resultLabel',
              excludeSemantics: true,
              onTap: () => onSelect(cell),
              child: Material(
                color: background,
                shape: border,
                child: InkWell(
                  key: ValueKey('crossword-cell-$cell'),
                  customBorder: border,
                  onTap: () => onSelect(cell),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (letter != null)
                        Text(
                          letter,
                          style: letterStyle?.copyWith(color: foreground),
                        ),
                      if (result != null)
                        PositionedDirectional(
                          end: 3,
                          top: 3,
                          child: Icon(
                            result ? Icons.check : Icons.priority_high,
                            size: 13,
                            color: foreground,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
