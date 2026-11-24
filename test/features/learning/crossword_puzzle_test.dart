import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/features/learning/domain/crossword_puzzle.dart';

void main() {
  test('authored clue intersections use the same answer letter', () {
    final expectedCells = <int, String>{};
    for (final clue in CrosswordPuzzle.travel) {
      for (final (position, cell) in clue.cells.indexed) {
        expect(cell, inInclusiveRange(0, 24));
        expect(
          expectedCells.putIfAbsent(cell, () => clue.answer[position]),
          clue.answer[position],
        );
      }
    }
  });

  test(
    'checking validates actual letters and edits clear intersecting results',
    () {
      final puzzle = CrosswordPuzzle()..enter('train');
      final [train, track, ice, cab] = CrosswordPuzzle.travel;
      puzzle
        ..selectClue(track)
        ..enter('rack')
        ..selectClue(ice)
        ..enter('ce')
        ..selectClue(cab)
        ..enter('ab')
        ..check();

      expect(puzzle.solved, [train, track, ice, cab]);

      puzzle
        ..selectCell(0)
        ..enter('x');
      expect(puzzle.resultAt(0), isNull);
      expect(puzzle.solved, [ice, cab]);

      puzzle.check();
      expect(puzzle.resultAt(0), isFalse);
      expect(puzzle.letterAt(0), 'X');
    },
  );

  test('ignores nonletters and offers contextual English spelling hints', () {
    final puzzle = CrosswordPuzzle()..enter('¡tr2ß');
    expect(puzzle.activeCell, 2);
    expect(puzzle.suggestions, ['TRAIN', 'TRUCK', 'TRAIL']);
    puzzle
      ..selectCell(0)
      ..erase();
    expect(puzzle.suggestions, isEmpty);
    expect(puzzle.letterAt(0), isNull);
  });

  test('reports accepted board edits and suppresses unchanged input', () {
    final puzzle = CrosswordPuzzle();
    expect(puzzle.enter('7!?'), isFalse);
    expect(puzzle.erase(), isFalse);
    expect(puzzle.enter('train'), isTrue);
    expect(puzzle.enter('n'), isFalse);
    expect(puzzle.erase(), isTrue);
    expect(puzzle.enter('n'), isTrue);
    puzzle.selectClue(CrosswordPuzzle.travel.first);
    expect(puzzle.enter('t'), isTrue);
    expect(puzzle.activeCell, 1);
  });
}
