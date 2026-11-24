enum AssessmentLevel { a1, a2, b1, b2, c1, c2 }

final class VocabularyAssessmentItem {
  const VocabularyAssessmentItem(
    this.level,
    this.word,
    this.options,
    this.correctIndex,
  );

  final AssessmentLevel level;
  final String word;
  final List<String> options;
  final int correctIndex;

  int get weight => level.index + 1;
}

// Keep this version stable for history and sessions resumed after an update.
const vocabularyAssessmentV1 = <VocabularyAssessmentItem>[
  VocabularyAssessmentItem(AssessmentLevel.a1, 'bread', [
    'ชีส',
    'ขนมปัง',
    'ข้าว',
    'น้ำตาล',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.a1, 'window', [
    'หน้าต่าง',
    'ประตู',
    'กำแพง',
    'บันได',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.a1, 'sister', [
    'น้าชาย',
    'พี่ชายหรือน้องชาย',
    'ลูกสาว',
    'พี่สาวหรือน้องสาว',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.a1, 'open', [
    'ปิด',
    'ถือ',
    'เปิด',
    'ผลัก',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.a1, 'early', [
    'สาย',
    'บ่อย',
    'เร็วกว่ากำหนด',
    'ตรงเวลา',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.a2, 'borrow', [
    'ให้ยืม',
    'บริจาค',
    'ซื้อ',
    'ยืม',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.a2, 'patient', [
    'อดทน',
    'ใจร้อน',
    'อ่อนแอ',
    'ระมัดระวัง',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.a2, 'entrance', [
    'ชั้นวางของ',
    'ทางเข้า',
    'ทางออก',
    'เคาน์เตอร์',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.a2, 'instead', [
    'บางที',
    'ในที่สุด',
    'ด้วยเช่นกัน',
    'แทนกัน',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.a2, 'journey', [
    'การจอง',
    'การเดินทาง',
    'การรอคอย',
    'การนัดหมาย',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.b1, 'afford', [
    'มีกำลังจ่าย',
    'ต่อรองราคา',
    'สร้างรายได้',
    'คืนเงิน',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.b1, 'evidence', [
    'คำแนะนำ',
    'ข้อสงสัย',
    'หลักฐาน',
    'ข้อกำหนด',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.b1, 'predict', [
    'ปฏิเสธ',
    'ทำนาย',
    'ประกาศ',
    'รับรอง',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.b1, 'reliable', [
    'ไม่แน่นอน',
    'คุ้มค่า',
    'เปราะบาง',
    'เชื่อถือได้',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.b1, 'gradually', [
    'อย่างเต็มใจ',
    'อย่างกะทันหัน',
    'อย่างค่อยเป็นค่อยไป',
    'อย่างสม่ำเสมอ',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.b2, 'inevitable', [
    'หลีกเลี่ยงไม่ได้',
    'เห็นพ้องกัน',
    'คาดการณ์ไม่ได้',
    'ทดแทนได้',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.b2, 'allocate', [
    'รวบรวม',
    'บริโภค',
    'จัดสรร',
    'ยกเลิก',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.b2, 'contradict', [
    'ขัดแย้งกับ',
    'กล่าวซ้ำ',
    'รับรอง',
    'สรุป',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.b2, 'consequence', [
    'ข้อยกเว้น',
    'ข้อเสนอ',
    'คำสั่ง',
    'ผลที่ตามมา',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.b2, 'reluctant', [
    'คาดหวัง',
    'ไม่เต็มใจ',
    'ไม่รู้ตัว',
    'อยากรู้อยากเห็น',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.c1, 'substantiate', [
    'บิดเบือนข้ออ้าง',
    'ถอนข้ออ้าง',
    'ยืนยันด้วยหลักฐาน',
    'ย่อข้อเขียน',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.c1, 'plausible', [
    'เป็นไปไม่ได้',
    'ดูสมเหตุสมผล',
    'สรุปได้แน่นอน',
    'สื่อความคลุมเครือ',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.c1, 'disparity', [
    'ความเหลื่อมล้ำ',
    'ความคล้ายคลึง',
    'ความร่วมมือ',
    'ความต่อเนื่อง',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.c1, 'alleviate', [
    'ทำให้รุนแรงขึ้น',
    'เลื่อนเวลา',
    'แทนที่',
    'บรรเทา',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.c1, 'inadvertently', [
    'อย่างจงใจ',
    'โดยเปิดเผย',
    'โดยไม่ตั้งใจ',
    'อย่างลับ ๆ',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.c2, 'equivocal', [
    'ชัดเจน',
    'ตีความได้หลายทาง',
    'ลำเอียงอย่างชัดแจ้ง',
    'เป็นรูปธรรม',
  ], 1),
  VocabularyAssessmentItem(AssessmentLevel.c2, 'obfuscate', [
    'ชี้แจง',
    'ให้คำจำกัดความ',
    'ประกาศ',
    'ทำให้เข้าใจยาก',
  ], 3),
  VocabularyAssessmentItem(AssessmentLevel.c2, 'intransigent', [
    'ไม่ยอมประนีประนอม',
    'ไม่น่าเชื่อถือ',
    'ปรับตัวได้',
    'ขาดระเบียบ',
  ], 0),
  VocabularyAssessmentItem(AssessmentLevel.c2, 'perfunctory', [
    'ละเอียดรอบคอบ',
    'มีพิธีรีตอง',
    'ทำพอเป็นพิธี',
    'เกิดขึ้นเอง',
  ], 2),
  VocabularyAssessmentItem(AssessmentLevel.c2, 'vicissitude', [
    'เหตุการณ์พลิกผัน',
    'ความแน่นอน',
    'ช่วงพัก',
    'ชัยชนะ',
  ], 0),
];

final class VocabularyAssessmentResult {
  VocabularyAssessmentResult._({
    required this.weightedScore,
    required this.maxWeightedScore,
    required this.correct,
    required this.unanswered,
    required this.correctByLevel,
  });

  factory VocabularyAssessmentResult.score(
    List<VocabularyAssessmentItem> items,
    List<int?> answers,
  ) {
    if (items.length != answers.length) {
      throw ArgumentError('Assessment answers must cover the item positions.');
    }
    var weightedScore = 0;
    var maxWeightedScore = 0;
    var correct = 0;
    var unanswered = 0;
    final correctByLevel = {
      for (final level in AssessmentLevel.values) level: 0,
    };
    for (final (index, item) in items.indexed) {
      maxWeightedScore += item.weight;
      final answer = answers[index];
      if (answer == null) {
        unanswered++;
      } else if (answer < 0 || answer >= item.options.length) {
        throw ArgumentError.value(answer, 'answers[$index]');
      } else if (answer == item.correctIndex) {
        correct++;
        weightedScore += item.weight;
        correctByLevel.update(item.level, (count) => count + 1);
      }
    }
    return VocabularyAssessmentResult._(
      weightedScore: weightedScore,
      maxWeightedScore: maxWeightedScore,
      correct: correct,
      unanswered: unanswered,
      correctByLevel: Map.unmodifiable(correctByLevel),
    );
  }

  final int weightedScore;
  final int maxWeightedScore;
  final int correct;
  final int unanswered;
  final Map<AssessmentLevel, int> correctByLevel;

  bool passes(AssessmentLevel level) => (correctByLevel[level] ?? 0) >= 4;

  AssessmentLevel? get suggestedReview {
    for (final level in AssessmentLevel.values) {
      if (!passes(level)) return level;
    }
    return null;
  }
}

final class VocabularyAssessmentRun {
  const VocabularyAssessmentRun({
    required this.id,
    required this.startedAt,
    required this.finishedAt,
    required this.items,
    required this.answers,
    required this.currentIndex,
    required this.revision,
  });

  final String id;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final List<VocabularyAssessmentItem> items;
  final List<int?> answers;
  final int currentIndex;
  final int revision;

  VocabularyAssessmentResult get result =>
      VocabularyAssessmentResult.score(items, answers);

  int get answeredCount => answers.whereType<int>().length;

  Duration elapsedAt(DateTime now) {
    final elapsed = (finishedAt ?? now).difference(startedAt);
    return elapsed.isNegative ? Duration.zero : elapsed;
  }
}

sealed class VocabularyAssessmentAction {
  const VocabularyAssessmentAction();
}

final class ChooseAssessmentAnswer extends VocabularyAssessmentAction {
  const ChooseAssessmentAnswer(this.itemIndex, this.optionIndex);

  final int itemIndex;
  final int optionIndex;
}

final class JumpToAssessmentItem extends VocabularyAssessmentAction {
  const JumpToAssessmentItem(this.index);

  final int index;
}

final class SubmitVocabularyAssessment extends VocabularyAssessmentAction {
  const SubmitVocabularyAssessment();
}
