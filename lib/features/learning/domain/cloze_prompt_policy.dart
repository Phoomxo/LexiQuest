import 'learning_evidence_contract.dart';
import 'learning_models.dart';

abstract final class ClozePromptPolicy {
  static const _baseSpellings = ['platform', 'ticket'];
  static const _baseMeanings = ['ชานชาลา', 'ตั๋ว'];
  static const _additionalDistractors = {
    'luggage': 'สัมภาระ',
    'receipt': 'ใบเสร็จ',
  };
  static const spellings = [..._baseSpellings, 'luggage', 'receipt'];
  static const meanings = [..._baseMeanings, 'สัมภาระ', 'ใบเสร็จ'];

  static const _sourcePin =
      '21b34eaa:docs/design/2026-11-13-design-reset/learn_frames.py:157-171';

  // The authored alternatives complete this exact sentence grammatically.
  static const _typedAlternative = 'platform number';

  static bool supportsTarget(QuizWord word) =>
      _matches(word, 'platform', 'ชานชาลา') &&
      _key(word.partOfSpeech) == 'noun';

  static String? distractorMeaning(String? option) => switch (option) {
    null => null,
    final text => switch (_key(text)) {
      'ticket' => 'ตั๋ว',
      final key => _additionalDistractors[key],
    },
  };

  static List<QuizQuestion> build({
    required List<QuizWord> words,
    required QuizPromptKind kind,
    Set<String>? targetWordIds,
  }) {
    if (kind != QuizPromptKind.clozeChoice &&
        kind != QuizPromptKind.clozeTyped) {
      return const [];
    }

    final seenIds = <String>{};
    final repeatedIds = <String>{};
    final byCategory = <String, List<QuizWord>>{};
    for (final word in words) {
      if (!seenIds.add(word.id)) repeatedIds.add(word.id);
      if (_baseSpellings.contains(_key(word.spelling)) ||
          _baseMeanings.contains(_key(word.meaning))) {
        byCategory.putIfAbsent(word.categoryId, () => []).add(word);
      }
    }

    final questions = <QuizQuestion>[];
    for (final entry in byCategory.entries) {
      final candidates = entry.value;
      if (candidates.length != 2 ||
          !LearningEvidenceContract.validIdentifier(entry.key) ||
          candidates.any(
            (word) =>
                repeatedIds.contains(word.id) ||
                !LearningEvidenceContract.validIdentifier(word.id) ||
                _key(word.partOfSpeech) != 'noun',
          )) {
        continue;
      }

      final platform = candidates.where(supportsTarget).firstOrNull;
      final ticket = candidates
          .where((word) => _matches(word, 'ticket', 'ตั๋ว'))
          .firstOrNull;
      if (platform == null ||
          ticket == null ||
          (targetWordIds != null && !targetWordIds.contains(platform.id))) {
        continue;
      }

      final extraOptions = <String>[];
      if (kind == QuizPromptKind.clozeChoice) {
        for (final MapEntry(:key, :value) in _additionalDistractors.entries) {
          final matching = words.where(
            (word) =>
                word.categoryId == entry.key && _key(word.spelling) == key,
          );
          if (matching.length != 1) break;
          final word = matching.single;
          if (!_matches(word, key, value) ||
              _key(word.partOfSpeech) != 'noun' ||
              repeatedIds.contains(word.id) ||
              !LearningEvidenceContract.validIdentifier(word.id)) {
            break;
          }
          extraOptions.add(word.spelling);
        }
      }

      questions.add(
        QuizQuestion.cloze(
          word: platform,
          kind: kind,
          prompt: 'The train is at ____ two.',
          options: kind != QuizPromptKind.clozeChoice
              ? const []
              : extraOptions.length == _additionalDistractors.length
              ? [
                  ticket.spelling,
                  extraOptions.first,
                  platform.spelling,
                  extraOptions.last,
                ]
              : [platform.spelling, ticket.spelling],
          translation: 'รถไฟจอดอยู่ที่ชานชาลาสอง',
          acceptedAnswers: [
            platform.spelling,
            if (kind == QuizPromptKind.clozeTyped) _typedAlternative,
          ],
          sourcePin: _sourcePin,
        ),
      );
    }
    return List.unmodifiable(questions);
  }

  static bool _matches(QuizWord word, String spelling, String meaning) =>
      _key(word.spelling) == spelling && _key(word.meaning) == meaning;

  static String _key(String value) => value.trim().toLowerCase();
}
