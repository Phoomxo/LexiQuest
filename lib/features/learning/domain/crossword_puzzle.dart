final class CrosswordClue {
  const CrosswordClue({
    required this.label,
    required this.hint,
    required this.answer,
    required this.meaning,
    required this.start,
    required this.step,
    required this.candidates,
  });

  final String label;
  final String hint;
  final String answer;
  final String meaning;
  final int start;
  final int step;
  final List<String> candidates;

  Iterable<int> get cells sync* {
    for (var index = 0; index < answer.length; index++) {
      yield start + index * step;
    }
  }
}

final class CrosswordPuzzle {
  static const size = 5;
  static const travel = [
    CrosswordClue(
      label: '1 แนวนอน',
      hint: 'A vehicle that carries people or goods on rails.',
      answer: 'TRAIN',
      meaning: 'รถไฟ',
      start: 0,
      step: 1,
      candidates: ['TRAIN', 'TRUCK', 'TRAIL'],
    ),
    CrosswordClue(
      label: '1 แนวตั้ง',
      hint: 'The rails a train runs on.',
      answer: 'TRACK',
      meaning: 'รางรถไฟ',
      start: 0,
      step: size,
      candidates: ['TRACK', 'TRAIN', 'TRAIL'],
    ),
    CrosswordClue(
      label: '2 แนวตั้ง',
      hint: 'Water that has frozen solid.',
      answer: 'ICE',
      meaning: 'น้ำแข็ง',
      start: 3,
      step: size,
      candidates: ['ICE', 'INK', 'IVY'],
    ),
    CrosswordClue(
      label: '3 แนวนอน',
      hint: 'Another word for a taxi, in three letters.',
      answer: 'CAB',
      meaning: 'รถแท็กซี่',
      start: 15,
      step: 1,
      candidates: ['CAB', 'CAR', 'CAP'],
    ),
  ];

  static final _englishLetter = RegExp(r'^[A-Za-z]$');

  final _letters = <int, String>{};
  final _checked = <int, bool>{};
  CrosswordClue _activeClue = travel.first;
  int _activeCell = travel.first.start;

  CrosswordClue get activeClue => _activeClue;
  int get activeCell => _activeCell;

  String? letterAt(int cell) => _letters[cell];
  bool? resultAt(int cell) => _checked[cell];

  Iterable<CrosswordClue> cluesAt(int cell) =>
      travel.where((clue) => clue.cells.contains(cell));

  Iterable<CrosswordClue> get solved => travel.where(isSolved);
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
    for (final clue in travel) {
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
