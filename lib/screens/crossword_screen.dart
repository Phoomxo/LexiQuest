import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../config/m3_theme.dart';
import '../features/learning/application/learning_use_cases.dart';
import '../features/learning/domain/arcade_result.dart';
import '../features/learning/domain/crossword_puzzle.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../features/vocabulary/domain/vocabulary_failure.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../widgets/adaptive_content_pane.dart';
import 'select_category_for_quiz.dart';

class CrosswordScreen extends StatefulWidget {
  const CrosswordScreen({
    super.key,
    this.vocabulary,
    this.learning,
    this.expectedOwnerId,
  });

  final VocabularyUseCases? vocabulary;
  final LearningUseCases? learning;
  final String? expectedOwnerId;

  @override
  State<CrosswordScreen> createState() => _CrosswordScreenState();
}

class _CrosswordScreenState extends State<CrosswordScreen> {
  AppDependencies? _scope;
  VocabularyUseCases? _vocabulary;
  LearningUseCases? _learning;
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
    final learning = widget.learning ?? scope?.learning;
    final ownerId = widget.expectedOwnerId;
    if (_load != null &&
        identical(scope, _scope) &&
        identical(vocabulary, _vocabulary) &&
        identical(learning, _learning) &&
        ownerId == _ownerId) {
      return;
    }
    _ownerChanges?.cancel();
    _scope = scope;
    _vocabulary = vocabulary;
    _learning = learning;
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
          learning: _learning,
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
                : ListView(
                    shrinkWrap: true,
                    children: [
                      const Text(
                        'เพิ่มคำภาษาอังกฤษ 2–8 ตัวอักษรพร้อมความหมายลงในคลังเพื่อเริ่มเกม',
                        textAlign: TextAlign.center,
                      ),
                      if (_ownerId case final ownerId?
                          when _learning?.supportsArcadeResults == true)
                        _CrosswordHistory(
                          learning: _learning!,
                          ownerId: ownerId,
                        ),
                    ],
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
    required this.learning,
  });
  final CrosswordPuzzle puzzle;
  final VocabularyUseCases vocabulary;
  final LearningUseCases? learning;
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
  bool _editing = false;
  bool _showSuggestions = false;
  String? _feedback;
  String? _libraryMessage;
  final String _attemptId = const Uuid().v4();
  bool _savingResult = false;
  bool _resultPending = false;
  ArcadeResult? _result;
  bool get _canEdit => !_resultPending && _result == null;

  @override
  void dispose() {
    _contentScroll.dispose();
    _letterInput.dispose();
    _letterFocus.dispose();
    super.dispose();
  }

  void _select(VoidCallback select) {
    if (!_canEdit) return;
    setState(() {
      select();
      _editing = true;
      _loadActiveLetter();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _inputAnchor.currentContext;
      if (anchor != null && ModalRoute.isCurrentOf(anchor) == true) {
        _letterFocus.requestFocus();
        unawaited(
          Scrollable.ensureVisible(
            anchor,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ),
        );
      }
    });
    unawaited(HapticFeedback.selectionClick());
  }

  void _changeLetter(String input, {bool fromKeyboard = false}) {
    if (!_canEdit) return;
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
    if (!_canEdit) return;
    _letterFocus.unfocus();
    setState(() {
      _editing = false;
      _puzzle.check();
      final remaining = _puzzle.clues.length - _puzzle.solved.length;
      _feedback = remaining == 0
          ? 'ไขปริศนาครบทุกคำแล้ว'
          : 'เหลืออีก $remaining คำ แตะช่องเพื่อเติมหรือแก้ตัวอักษร';
    });
    _contentScroll.jumpTo(0);
    if (_puzzle.solved.length == _puzzle.clues.length) {
      if (widget.learning?.supportsArcadeResults == true) {
        unawaited(_saveResult());
      } else {
        setState(
          () => _feedback = 'ไขปริศนาครบทุกคำแล้ว · ประวัติการเล่นยังไม่พร้อม',
        );
      }
    }
  }

  Future<void> _saveResult() async {
    final learning = widget.learning;
    if (learning == null ||
        _savingResult ||
        _result != null ||
        _puzzle.solved.length != _puzzle.clues.length) {
      return;
    }
    setState(() {
      _savingResult = true;
      _resultPending = true;
    });
    try {
      final result = await learning.completeArcade(
        expectedOwnerId: widget.expectedOwnerId,
        game: ArcadeGame.crossword,
        attemptId: _attemptId,
        solved: _puzzle.solved.length,
        total: _puzzle.clues.length,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _resultPending = false;
        _feedback = 'ไขปริศนาครบทุกคำแล้ว · บันทึกผลแล้ว';
      });
    } catch (_) {
      if (mounted) setState(() => _feedback = 'ยังยืนยันการบันทึกผลไม่ได้');
    } finally {
      if (mounted) setState(() => _savingResult = false);
    }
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
        title: M3Theme.appBarTitle(context, 'ปริศนาอักษรไขว้ 8 × 8'),
      ),
      body: SafeArea(
        child: AdaptiveContentPane(
          maxWidth: AdaptiveContentPane.formMaxWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('crossword-content'),
                  controller: _contentScroll,
                  padding: const EdgeInsets.all(16),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.manual,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CrosswordGrid(
                        puzzle: _puzzle,
                        onSelect: _canEdit
                            ? (cell) => _select(() => _puzzle.selectCell(cell))
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        'คำใบ้ข้อปัจจุบัน · ${clue.label}',
                                        key: const ValueKey(
                                          'crossword-current-clue',
                                        ),
                                        style: styles.titleSmall?.copyWith(
                                          color: M3Theme.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'พิมพ์คำตอบข้อนี้',
                                    onPressed: _canEdit
                                        ? () => _select(
                                            () => _puzzle.selectClue(clue),
                                          )
                                        : null,
                                    icon: const Icon(Icons.keyboard_outlined),
                                  ),
                                ],
                              ),
                              Text(clue.hint, style: styles.titleMedium),
                              Text(
                                '${clue.answer.length} ตัวอักษร · ไขได้ ${_puzzle.solved.length} จาก ${_puzzle.clues.length} คำ',
                                style: styles.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final step in [1, CrosswordPuzzle.size])
                                    ChoiceChip(
                                      label: Text(
                                        step == 1 ? 'แนวนอน' : 'แนวตั้ง',
                                      ),
                                      selected: clue.step == step,
                                      selectedColor: Theme.of(
                                        context,
                                      ).colorScheme.primaryContainer,
                                      shape: const StadiumBorder(),
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.padded,
                                      showCheckmark: false,
                                      onSelected:
                                          !_canEdit ||
                                              !_puzzle.clues.any(
                                                (word) => word.step == step,
                                              )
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
                            ],
                          ),
                        ),
                      ),
                      if (_editing) ...[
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
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (_editing)
                            TextButton(
                              onPressed:
                                  _puzzle.letterAt(_puzzle.activeCell) == null
                                  ? null
                                  : () => _changeLetter(''),
                              child: const Text('ลบช่องที่เลือก'),
                            ),
                          if (suggestions.isNotEmpty)
                            TextButton(
                              onPressed: () => setState(
                                () => _showSuggestions = !_showSuggestions,
                              ),
                              child: Text(
                                _showSuggestions
                                    ? 'ซ่อนคำแนะนำ'
                                    : 'ดูคำแนะนำการสะกด',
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
                      if (_resultPending && !_savingResult)
                        OutlinedButton(
                          onPressed: _saveResult,
                          child: const Text('ลองบันทึกผลอีกครั้ง'),
                        ),
                      for (final word in _puzzle.clues.where(
                        (word) => word.step == clue.step && word != clue,
                      ))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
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
                          onTap: _canEdit
                              ? () => _select(() => _puzzle.selectClue(word))
                              : null,
                        ),
                      for (final word in _puzzle.solved)
                        OutlinedButton.icon(
                          onPressed: _openingLibrary
                              ? null
                              : () => _saveWord(word),
                          icon: const Icon(Icons.bookmark_add_outlined),
                          label: Text('เก็บคำ ${word.answer}'),
                        ),
                      if (_libraryMessage case final message?)
                        Semantics(liveRegion: true, child: Text(message)),
                      if (widget.learning case final learning?
                          when learning.supportsArcadeResults)
                        _CrosswordHistory(
                          learning: learning,
                          ownerId: widget.expectedOwnerId,
                          completed: _result,
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: M3Theme.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  key: const ValueKey('crossword-check-button'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: M3Theme.mastery,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _puzzle.hasLetters && _canEdit ? _check : null,
                  icon: const Icon(Icons.check),
                  label: const Text('ตรวจตัวอักษร'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CrosswordHistory extends StatefulWidget {
  const _CrosswordHistory({
    required this.learning,
    required this.ownerId,
    this.completed,
  });
  final LearningUseCases learning;
  final String ownerId;
  final ArcadeResult? completed;

  @override
  State<_CrosswordHistory> createState() => _CrosswordHistoryState();
}

class _CrosswordHistoryState extends State<_CrosswordHistory> {
  late Future<ArcadeResult?> _latest = _read();

  Future<ArcadeResult?> _read() => widget.learning.latestArcadeResult(
    expectedOwnerId: widget.ownerId,
    game: ArcadeGame.crossword,
  );

  @override
  void didUpdateWidget(_CrosswordHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId ||
        !identical(oldWidget.learning, widget.learning)) {
      _latest = _read();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ArcadeResult?>(
    future: _latest,
    builder: (context, snapshot) {
      if (widget.completed == null &&
          snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final latest = widget.completed ?? snapshot.data;
      if (latest != null) {
        return ListTile(
          leading: const Icon(Icons.history),
          title: const Text('ผลอักษรไขว้ล่าสุด'),
          subtitle: Text(
            'ไขได้ ${latest.solved} จาก ${latest.total} คำ',
            key: const ValueKey('crossword-history-score'),
          ),
        );
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => _latest = _read()),
          child: const Text('ลองอ่านผลอักษรไขว้ล่าสุดอีกครั้ง'),
        );
      }
      return const SizedBox.shrink();
    },
  );
}

String _cellPosition(int cell) =>
    'แถว ${cell ~/ CrosswordPuzzle.size + 1} หลัก ${cell % CrosswordPuzzle.size + 1}';

class _CrosswordGrid extends StatelessWidget {
  const _CrosswordGrid({required this.puzzle, required this.onSelect});

  static const _cellSize = 48.0;
  static const _cellGap = 2.0;
  static const _boardWidth =
      CrosswordPuzzle.size * _cellSize + (CrosswordPuzzle.size - 1) * _cellGap;

  final CrosswordPuzzle puzzle;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final letterStyle = Theme.of(context).textTheme.titleSmall;
    final board = SizedBox(
      width: _boardWidth,
      child: GridView.builder(
        key: const ValueKey('crossword-grid'),
        primary: false,
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: CrosswordPuzzle.size,
          crossAxisSpacing: _cellGap,
          mainAxisSpacing: _cellGap,
        ),
        itemCount: CrosswordPuzzle.size * CrosswordPuzzle.size,
        itemBuilder: (context, cell) {
          if (puzzle.cluesAt(cell).isEmpty) {
            return DecoratedBox(
              decoration: BoxDecoration(
                color: M3Theme.ink,
                borderRadius: BorderRadius.circular(6),
              ),
            );
          }
          final letter = puzzle.letterAt(cell);
          final result = puzzle.resultAt(cell);
          final selected = cell == puzzle.activeCell;
          final foreground = switch (result) {
            true => colors.onSecondaryContainer,
            false => colors.onErrorContainer,
            null => colors.onSurface,
          };
          final background = switch (result) {
            true => colors.secondaryContainer,
            false => colors.errorContainer,
            null => selected ? colors.primaryContainer : colors.surface,
          };
          final border = RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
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
            button: onSelect != null,
            selected: selected,
            label: '${_cellPosition(cell)} ${letter ?? 'ว่าง'}$resultLabel',
            excludeSemantics: true,
            onTap: onSelect == null ? null : () => onSelect!(cell),
            child: Material(
              color: background,
              shape: border,
              child: InkWell(
                key: ValueKey('crossword-cell-$cell'),
                customBorder: border,
                onTap: onSelect == null ? null : () => onSelect!(cell),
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
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _boardWidth) return Center(child: board);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              key: const ValueKey('crossword-board-scroll'),
              scrollDirection: Axis.horizontal,
              child: board,
            ),
            const SizedBox(height: 4),
            Text(
              'ปัดกระดานด้านข้างเพื่อดูครบ 8 คอลัมน์',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}
