import 'dart:math';

typedef CrosswordWord = ({
  String spelling,
  String meaning,
  String partOfSpeech,
});

final class CrosswordClue {
  const CrosswordClue({
    required this.label,
    required this.hint,
    required this.answer,
    required this.meaning,
    required this.start,
    required this.step,
    required this.candidates,
    required this.partOfSpeech,
  });

  final String label;
  final String hint;
  final String answer;
  final String meaning;
  final int start;
  final int step;
  final List<String> candidates;
  final String partOfSpeech;

  Iterable<int> get cells sync* {
    for (var index = 0; index < answer.length; index++) {
      yield start + index * step;
    }
  }
}

final class CrosswordPuzzle {
  CrosswordPuzzle._(this.clues);

  static const size = 8;
  final List<CrosswordClue> clues;
  static final _eligible = RegExp('^[a-zA-Z]{2,8}\$');

  static CrosswordPuzzle? generate(
    Iterable<CrosswordWord> library, {
    Random? random,
  }) {
    final rng = random ?? Random();
    final unique = <String, CrosswordWord>{};
    for (final word in library) {
      final spelling = word.spelling.trim();
      if (!_eligible.hasMatch(spelling) || word.meaning.trim().isEmpty) {
        continue;
      }
      unique.putIfAbsent(spelling.toUpperCase(), () => word);
    }
    if (unique.isEmpty) return null;
    final all = unique.keys.toList()..shuffle(rng);
    final sample = all.take(80).toList();
    List<({String answer, int start, int step})> best = [];
    for (var trial = 0; trial < 8; trial++) {
      sample.shuffle(rng);
      final first = sample.first;
      final start = sample.length == 1
          ? 0
          : size * (size ~/ 2) + (size - first.length) ~/ 2;
      final placed = [(answer: first, start: start, step: 1)];
      final board = <(int, int), String>{
        for (var i = 0; i < first.length; i++)
          (start ~/ size, start % size + i): first[i],
      };
      for (final answer in sample.skip(1)) {
        final spots = <({String answer, int start, int step})>[];
        for (final (row, col) in board.keys) {
          for (var offset = 0; offset < answer.length; offset++) {
            if (answer[offset] != board[(row, col)]) continue;
            for (final step in [1, size]) {
              final dr = step == size ? 1 : 0;
              final dc = 1 - dr;
              final r = row - dr * offset;
              final c = col - dc * offset;
              if (_fits(board, answer, r, c, dr, dc)) {
                spots.add((answer: answer, start: r * size + c, step: step));
              }
            }
          }
        }
        if (spots.isEmpty) continue;
        final spot = spots[rng.nextInt(spots.length)];
        placed.add(spot);
        for (var i = 0; i < answer.length; i++) {
          final cell = spot.start + i * spot.step;
          board[(cell ~/ size, cell % size)] = answer[i];
        }
        if (placed.length == 8) break;
      }
      if (placed.length > best.length) best = placed;
      if (best.length == min(8, sample.length)) break;
    }
    final starts = best.map((word) => word.start).toSet().toList()..sort();
    return CrosswordPuzzle._(
      List.unmodifiable([
        for (final word in best)
          CrosswordClue(
            label:
                '${starts.indexOf(word.start) + 1} ${word.step == 1 ? 'แนวนอน' : 'แนวตั้ง'}',
            start: word.start,
            step: word.step,
            answer: word.answer,
            hint: unique[word.answer]!.meaning,
            meaning: unique[word.answer]!.meaning,
            partOfSpeech: unique[word.answer]!.partOfSpeech,
            candidates: [
              word.answer,
              ...sample
                  .where(
                    (candidate) =>
                        candidate != word.answer &&
                        candidate.length == word.answer.length,
                  )
                  .take(8),
            ],
          ),
      ]),
    );
  }

  static bool _fits(
    Map<(int, int), String> board,
    String answer,
    int row,
    int col,
    int dr,
    int dc,
  ) {
    if (row < 0 ||
        col < 0 ||
        row + (answer.length - 1) * dr >= size ||
        col + (answer.length - 1) * dc >= size ||
        board.containsKey((row - dr, col - dc)) ||
        board.containsKey((
          row + dr * answer.length,
          col + dc * answer.length,
        ))) {
      return false;
    }
    var newCells = 0;
    for (var i = 0; i < answer.length; i++) {
      final r = row + dr * i;
      final c = col + dc * i;
      final letter = board[(r, c)];
      if (letter != null) {
        if (letter != answer[i] ||
            board.containsKey((r - dr, c - dc)) ||
            board.containsKey((r + dr, c + dc))) {
          return false;
        }
      } else {
        if (board.containsKey((r - dc, c - dr)) ||
            board.containsKey((r + dc, c + dr))) {
          return false;
        }
        newCells++;
      }
    }
    return newCells > 0;
  }

  static final _englishLetter = RegExp(r'^[A-Za-z]$');

  final _letters = <int, String>{};
  final _checked = <int, bool>{};
  late CrosswordClue _activeClue = clues.first;
  late int _activeCell = clues.first.start;

  CrosswordClue get activeClue => _activeClue;
  int get activeCell => _activeCell;

  String? letterAt(int cell) => _letters[cell];
  bool? resultAt(int cell) => _checked[cell];

  Iterable<CrosswordClue> cluesAt(int cell) =>
      clues.where((clue) => clue.cells.contains(cell));

  Iterable<CrosswordClue> get solved => clues.where(isSolved);
  bool get hasLetters => _letters.isNotEmpty;

  bool isSolved(CrosswordClue clue) =>
      clue.cells.every((cell) => _checked[cell] == true);

  void selectClue(CrosswordClue clue) {
    _activeClue = clue;
    _activeCell = clue.cells.firstWhere(
      (cell) => !_letters.containsKey(cell),
      orElse: () => clue.start,
    );
  }

  void selectCell(int cell) {
    final crossing = cluesAt(cell).toList();
    if (crossing.isEmpty) return;
    if (!crossing.contains(activeClue)) {
      _activeClue = crossing.first;
    } else if (activeCell == cell && crossing.length > 1) {
      _activeClue = crossing.firstWhere((clue) => clue != activeClue);
    }
    _activeCell = cell;
  }

  bool enter(String input) {
    final cells = activeClue.cells.toList();
    final start = cells.indexOf(activeCell);
    var index = start;
    var changed = false;
    for (final letter in input.split('')) {
      if (!_englishLetter.hasMatch(letter)) continue;
      if (_write(cells[index], letter.toUpperCase())) changed = true;
      if (index == cells.length - 1) break;
      index++;
    }
    _activeCell = cells[index];
    return changed || index != start;
  }

  bool erase() => _write(activeCell, null);

  bool _write(int cell, String? letter) {
    if (_letters[cell] == letter) return false;
    _checked.remove(cell);
    if (letter == null) {
      _letters.remove(cell);
    } else {
      _letters[cell] = letter;
    }
    return true;
  }

  void check() {
    _checked.clear();
    for (final clue in clues) {
      for (final (index, cell) in clue.cells.indexed) {
        if (_letters[cell] case final letter?) {
          _checked[cell] = letter == clue.answer[index];
        }
      }
    }
  }

  List<String> get suggestions {
    final prefix = activeClue.cells
        .map(letterAt)
        .takeWhile((letter) => letter != null)
        .join();
    if (prefix.isEmpty || prefix.length >= activeClue.answer.length) {
      return const [];
    }
    return activeClue.candidates
        .where((candidate) => candidate.startsWith(prefix))
        .toList();
  }
}
