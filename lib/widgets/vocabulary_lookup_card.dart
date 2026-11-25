import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../features/vocabulary/domain/vocabulary_word.dart';
import '../services/object_vocabulary_database.dart';

class VocabularyLookupCard extends StatefulWidget {
  const VocabularyLookupCard({
    super.key,
    required this.vocabulary,
    required this.owner,
    required this.word,
    this.onSpeak,
  });
  final VocabularyUseCases vocabulary;
  final String owner;
  final String word;
  final VoidCallback? onSpeak;
  @override
  State<VocabularyLookupCard> createState() => _VocabularyLookupCardState();
}

class _VocabularyLookupCardState extends State<VocabularyLookupCard> {
  late final _matches = widget.vocabulary.searchWords(
    widget.word,
    expectedOwnerId: widget.owner,
  );
  bool _saving = false;
  bool _failed = false;

  Future<void> _bookmark(VocabularyWord word) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.vocabulary.setBookmarked(
        expectedOwnerId: widget.owner,
        wordId: word.id,
        bookmarked: true,
      );
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<VocabularyWord>>(
    stream: _matches,
    builder: (context, snapshot) {
      final matches =
          snapshot.data?.where(
            (row) =>
                row.normalizedSpelling == normalizeVocabularyText(widget.word),
          ) ??
          const <VocabularyWord>[];
      return Card(
        margin: EdgeInsets.zero,
        color: const Color(0xFFF0FAF6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFBDDDD1)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'คำที่เลือก ${widget.word}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (snapshot.hasError) const Text('อ่านคลังคำศัพท์ไม่ได้'),
              if (!snapshot.hasError && snapshot.hasData && matches.isEmpty)
                const Text('ยังไม่มีคำนี้ในคลังของคุณ'),
              for (final match in matches) ...[
                Text('${match.partOfSpeech} · ${match.meaning}'),
                if (const ObjectVocabularyDatabase().lookupBySpellingAndMeaning(
                      match.spelling,
                      match.meaning,
                    )
                    case final entry? when entry.phonetic.isNotEmpty)
                  Text(entry.phonetic),
                FilledButton.tonalIcon(
                  onPressed: _saving || match.isBookmarked
                      ? null
                      : () => _bookmark(match),
                  style: FilledButton.styleFrom(
                    foregroundColor: M3Theme.mastery,
                  ),
                  icon: Icon(
                    match.isBookmarked
                        ? Icons.bookmark
                        : Icons.bookmark_add_outlined,
                  ),
                  label: Text(
                    match.isBookmarked
                        ? 'อยู่ในคำที่เก็บไว้แล้ว'
                        : 'เก็บคำนี้ไว้ทบทวน',
                  ),
                ),
              ],
              if (widget.onSpeak != null)
                OutlinedButton.icon(
                  onPressed: widget.onSpeak,
                  icon: const Icon(Icons.volume_up_outlined),
                  label: const Text('ฟังเสียงอ่าน'),
                ),
              if (_failed) const Text('ยังบันทึกคำไม่ได้ ลองอีกครั้ง'),
            ],
          ),
        ),
      );
    },
  );
}
