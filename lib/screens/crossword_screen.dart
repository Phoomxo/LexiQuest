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
  AppDependencies? _scope;
  VocabularyUseCases? _vocabulary;
  String? _ownerId;
  StreamSubscription<String?>? _ownerChanges;
  Future<CrosswordPuzzle?>? _load;
  bool _invalid = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(CrosswordScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    final scope = AppDependenciesScope.maybeOf(context);
    final vocabulary = widget.vocabulary ?? scope?.vocabulary;
    final ownerId = widget.expectedOwnerId;
    if (_load != null &&
        identical(scope, _scope) &&
        identical(vocabulary, _vocabulary) &&
        ownerId == _ownerId) {
      return;
    }
    _ownerChanges?.cancel();
    _scope = scope;
    _vocabulary = vocabulary;
    _ownerId = ownerId;
    _invalid = false;
    void invalidate() {
      if (mounted && identical(scope, _scope) && ownerId == _ownerId) {
        setState(() => _invalid = true);
      }
    }

    _ownerChanges = scope?.watchActiveOwnerId()?.listen((active) {
      if (active != ownerId) invalidate();
    }, onError: (Object _) => invalidate());
    _load = vocabulary == null || ownerId == null
        ? Future.value(null)
        : _loadLibrary(vocabulary, ownerId);
  }

  Future<CrosswordPuzzle?> _loadLibrary(
    VocabularyUseCases vocabulary,
    String ownerId,
  ) async {
    final categories = await vocabulary
        .watchCategories(expectedOwnerId: ownerId)
        .first;
    final words = <CrosswordWord>[];
    for (final category in categories) {
      if (!mounted ||
          _invalid ||
          !identical(vocabulary, _vocabulary) ||
          ownerId != _ownerId) {
        return null;
      }
      if (category.ownerId != ownerId || category.isDeleted) continue;
      final rows = await vocabulary
          .watchWords(category.id, expectedOwnerId: ownerId)
          .first;
      for (final word in rows) {
        if (word.ownerId == ownerId && !word.isDeleted) {
          words.add((
            spelling: word.spelling,
            meaning: word.meaning,
            partOfSpeech: word.partOfSpeech,
          ));
        }
      }
    }
    if ((await vocabulary.owners.getOrCreateActiveOwner()).id != ownerId) {
      throw StateError('Crossword owner changed');
    }
    return CrosswordPuzzle.generate(words);
  }

  @override
  void dispose() {
    _ownerChanges?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) => FutureBuilder<CrosswordPuzzle?>(
    future: _load,
    builder: (context, snapshot) {
      if (!_invalid &&
          snapshot.connectionState == ConnectionState.done &&
          snapshot.data != null) {
        return _CrosswordGame(
          key: ObjectKey(snapshot.data),
          puzzle: snapshot.data!,
          vocabulary: _vocabulary!,
          expectedOwnerId: _ownerId!,
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('ปริศนาอักษรไขว้')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _invalid
                ? const Text('บัญชีเปลี่ยนแล้ว กรุณาเปิดเกมใหม่')
                : snapshot.hasError
                ? const Text('อ่านคลังคำศัพท์ไม่สำเร็จ กรุณาเปิดเกมใหม่')
                : snapshot.connectionState != ConnectionState.done
                ? const CircularProgressIndicator()
                : const Text(
                    'เพิ่มคำภาษาอังกฤษ 2–8 ตัวอักษรพร้อมความหมายลงในคลังเพื่อเริ่มเกม',
                    textAlign: TextAlign.center,
                  ),
          ),
        ),
      );
    },
  );
}

class _CrosswordGame extends StatefulWidget {
  const _CrosswordGame({
    super.key,
    required this.puzzle,
    required this.vocabulary,
    required this.expectedOwnerId,
  });
  final CrosswordPuzzle puzzle;
  final VocabularyUseCases vocabulary;
  final String expectedOwnerId;

  @override
  State<_CrosswordGame> createState() => _CrosswordGameState();
}

class _CrosswordGameState extends State<_CrosswordGame> {
  static final _englishLetters = FilteringTextInputFormatter.allow(
    RegExp('[a-zA-Z]'),
  );
  static final _letterEdit = TextInputFormatter.withFunction((before, after) {
    final filtered = _englishLetters.formatEditUpdate(before, after);
    return filtered.text.isEmpty && after.text.isNotEmpty ? before : filtered;
  });

  CrosswordPuzzle get _puzzle => widget.puzzle;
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
      final remaining = _puzzle.clues.length - _puzzle.solved.length;
      _feedback = remaining == 0
          ? 'ไขปริศนาครบทุกคำแล้ว'
          : 'เหลืออีก $remaining คำ แตะช่องเพื่อเติมหรือแก้ตัวอักษร';
    });
  }

  Future<void> _saveWord(CrosswordClue word) async {
    final scope = AppDependenciesScope.maybeOf(context);
    final vocabulary = widget.vocabulary;
    final ownerId = widget.expectedOwnerId;
    if (_openingLibrary ||
        !_puzzle.isSolved(word) ||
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
                    partOfSpeech: word.partOfSpeech,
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
              Text('คลังคำศัพท์ของฉัน 8 × 8', style: styles.titleLarge),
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
                'ไขได้ ${_puzzle.solved.length} จาก ${_puzzle.clues.length} คำ',
                style: styles.titleMedium,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final step in [1, CrosswordPuzzle.size])
                    ChoiceChip(
                      label: Text(step == 1 ? 'แนวนอน' : 'แนวตั้ง'),
                      selected: clue.step == step,
                      onSelected:
                          !_puzzle.clues.any((word) => word.step == step)
                          ? null
                          : (_) => setState(() {
                              _puzzle.selectClue(
                                _puzzle.clues.firstWhere(
                                  (word) => word.step == step,
                                ),
                              );
                              _loadActiveLetter();
                            }),
                    ),
                ],
              ),
              for (final word in _puzzle.clues.where(
                (word) => word.step == clue.step,
              ))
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
                  color: M3Theme.ink,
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
                      if (puzzle.clues
                              .where((word) => word.start == cell)
                              .firstOrNull
                          case final first?)
                        PositionedDirectional(
                          start: 2,
                          top: 0,
                          child: Text(
                            first.label.split(' ').first,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 9),
                          ),
                        ),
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
