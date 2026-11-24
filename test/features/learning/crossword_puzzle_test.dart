import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/features/learning/domain/crossword_puzzle.dart';

CrosswordWord _word(String spelling) =>
    (spelling: spelling, meaning: 'คำใบ้ $spelling', partOfSpeech: 'noun');

void main() {
  test('randomized layouts stay connected and match the source vocabulary', () {
    final library = [
      'train',
      'trail',
      'rails',
      'station',
      'ice',
      'cab',
      'track',
    ].map(_word);
    final layouts = <String>{};
    for (var seed = 0; seed < 20; seed++) {
      final puzzle = CrosswordPuzzle.generate(library, random: Random(seed))!;
      final board = <int, String>{};
      expect(puzzle.clues.map((clue) => clue.step), containsAll([1, 8]));
      for (final (index, clue) in puzzle.clues.indexed) {
        if (index > 0) expect(clue.cells.any(board.containsKey), isTrue);
        expect(clue.hint, _word(clue.answer.toLowerCase()).meaning);
        for (final (offset, cell) in clue.cells.indexed) {
          expect(cell, inInclusiveRange(0, 63));
          if (clue.step == 1) expect(cell ~/ 8, clue.start ~/ 8);
          expect(
            board.putIfAbsent(cell, () => clue.answer[offset]),
            clue.answer[offset],
          );
        }
        puzzle.selectClue(clue);
        for (final (offset, cell) in clue.cells.indexed) {
          if (puzzle.letterAt(cell) == null) {
            puzzle.selectCell(cell);
            puzzle.enter(clue.answer[offset]);
          }
        }
      }
      puzzle.check();
      expect(puzzle.solved, orderedEquals(puzzle.clues));
      final shared = board.keys.firstWhere(
        (cell) => puzzle.cluesAt(cell).length > 1,
      );
      final touched = puzzle.cluesAt(shared).toList();
      puzzle.selectCell(shared);
      puzzle.enter(puzzle.letterAt(shared) == 'X' ? 'Y' : 'X');
      expect(puzzle.resultAt(shared), isNull);
      puzzle.check();
      expect(puzzle.resultAt(shared), isFalse);
      expect(touched.any(puzzle.isSolved), isFalse);
      layouts.add(
        puzzle.clues
            .map((word) => '${word.answer}/${word.start}/${word.step}')
            .join(','),
      );
    }
    expect(layouts.length, greaterThan(1));
  });

  test(
    'empty, out-of-range and duplicate spellings yield only playable clues',
    () {
      expect(
        CrosswordPuzzle.generate([
          _word('a'),
          _word('two words'),
          _word('123'),
          _word('123456789'),
        ]),
        isNull,
      );
      final puzzle = CrosswordPuzzle.generate([
        _word('track'),
        _word('TRACK'),
      ])!;
      expect(puzzle.clues.single.answer, 'TRACK');
      expect(puzzle.enter('7!?'), isFalse);
      expect(puzzle.erase(), isFalse);
      expect(puzzle.enter('¡tr2ß'), isTrue);
      expect(puzzle.activeCell, 2);
      expect(puzzle.suggestions, ['TRACK']);
      puzzle.enter('ack');
      expect(puzzle.enter('k'), isFalse);
      expect(puzzle.erase(), isTrue);
      puzzle.enter('k');
      puzzle.check();
      expect(puzzle.solved.single, puzzle.activeClue);
      puzzle.selectCell(0);
      puzzle.erase();
      expect(puzzle.suggestions, isEmpty);
    },
  );
}
