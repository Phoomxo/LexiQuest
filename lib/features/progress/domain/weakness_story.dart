import 'progress_models.dart';

typedef _Sentence = ({String text, Set<String> targets});

/// Assembles a short reading from authored sentences for supported word senses.
abstract final class WeaknessStory {
  static const _travelSenses = <String, Set<String>>{
    'station': {'สถานี', 'สถานีรถไฟ'},
    'platform': {'ชานชาลา'},
    'ticket': {'ตั๋ว', 'ตั๋วโดยสาร'},
    'train': {'รถไฟ'},
    'luggage': {'สัมภาระ', 'กระเป๋าเดินทาง'},
  };

  static const _travel = <List<_Sentence>>[
    [
      (
        text: 'Mina arrives at the station with her luggage.',
        targets: {'station', 'luggage'},
      ),
      (
        text: 'Before leaving home, Mina checks her train ticket.',
        targets: {'train', 'ticket'},
      ),
    ],
    [
      (
        text: 'At the station, a sign tells her which platform to use.',
        targets: {'station', 'platform'},
      ),
      (
        text:
            'An attendant checks her train ticket and shows her the platform.',
        targets: {'train', 'ticket', 'platform'},
      ),
    ],
    [
      (
        text: 'She carries her luggage onto the train when it arrives.',
        targets: {'luggage', 'train'},
      ),
      (
        text: 'She keeps her ticket ready as she waits on the platform.',
        targets: {'ticket', 'platform'},
      ),
    ],
  ];

  static String? fromEvidence(Iterable<WeaknessEvidence> evidence) {
    final targets = <String>{};
    for (final word in evidence) {
      final spelling = word.spelling.trim().toLowerCase();
      if (_travelSenses[spelling]?.contains(word.meaning.trim()) == true) {
        targets.add(spelling);
      }
    }
    if (targets.isEmpty) return null;

    final sentences = <String>[];
    for (final choices in _travel) {
      var selected = choices.first;
      for (final choice in choices.skip(1)) {
        if (choice.targets.intersection(targets).length >
            selected.targets.intersection(targets).length) {
          selected = choice;
        }
      }
      sentences.add(selected.text);
      targets.removeAll(selected.targets);
    }
    return sentences.join('\n');
  }
}
