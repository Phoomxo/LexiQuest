import 'dart:convert';

/// Fixed review intervals specified by the flashcard design.
enum RecallRating {
  again(Duration(minutes: 5)),
  hard(Duration(hours: 28, minutes: 48)),
  good(Duration(days: 4, hours: 12)),
  easy(Duration(days: 12));

  const RecallRating(this.interval);
  final Duration interval;
  bool get isCorrect => this != again;

  static const _source = 'learner:self-rating:v2:';
  String get provenance => '$_source$name';

  /// Sync and export preserve provenance while keeping the card text local.
  static RecallRating? fromProvenance(
    String? value, {
    required String promptMode,
    required bool isCorrect,
  }) {
    if (value == null || !value.startsWith(_source)) return null;
    for (final rating in values) {
      if (value == rating.provenance &&
          promptMode == 'srsRecall' &&
          isCorrect == rating.isCorrect) {
        return rating;
      }
    }
    throw const FormatException('Inconsistent flashcard rating provenance');
  }
}

typedef SrsRecallSnapshot = ({
  String spelling,
  String meaning,
  String partOfSpeech,
});

String? encodeSrsRecallSnapshot(SrsRecallSnapshot? snapshot) {
  if (snapshot == null) return null;
  if (snapshot.spelling.trim().isEmpty || snapshot.meaning.trim().isEmpty) {
    throw ArgumentError('SRS recall requires a spelling and a meaning');
  }
  return jsonEncode({
    'v': 1,
    'kind': 'srsRecall',
    'spelling': snapshot.spelling,
    'meaning': snapshot.meaning,
    'partOfSpeech': snapshot.partOfSpeech,
  });
}

SrsRecallSnapshot decodeSrsRecallSnapshot(String source) {
  if (jsonDecode(source) case {
    'v': 1,
    'kind': 'srsRecall',
    'spelling': final String spelling,
    'meaning': final String meaning,
    'partOfSpeech': final String partOfSpeech,
  } when spelling.trim().isNotEmpty && meaning.trim().isNotEmpty) {
    return (spelling: spelling, meaning: meaning, partOfSpeech: partOfSpeech);
  }
  throw const FormatException('Invalid original SRS recall snapshot');
}
