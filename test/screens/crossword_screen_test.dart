import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/config/m3_theme.dart';
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/features/identity/data/drift_local_owner_repository.dart';
import 'package:vocab_learning_app/features/learning/application/learning_use_cases.dart';
import 'package:vocab_learning_app/features/learning/data/drift_learning_repository.dart';
import 'package:vocab_learning_app/features/learning/domain/arcade_result.dart';
import 'package:vocab_learning_app/features/vocabulary/application/vocabulary_use_cases.dart';
import 'package:vocab_learning_app/features/vocabulary/data/drift_vocabulary_repository.dart';
import 'package:vocab_learning_app/screens/crossword_screen.dart';
import 'package:vocab_learning_app/runtime/app_build_info.dart';

void main() {
  testWidgets(
    'shows the board above the clue at 320×640 and plays with Gboard at 200%',
    (tester) async {
      final impacts = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate' &&
            call.arguments == 'HapticFeedbackType.lightImpact') {
          impacts.add(call);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final database = AppDatabase(NativeDatabase.memory());
      int sequence = 0;
      String nextId() => 'synthetic-crossword-${++sequence}';
      DateTime now() => DateTime.utc(2026, 11, 24);
      final owners = DriftLocalOwnerRepository(
        database,
        generateId: nextId,
        nowUtc: now,
      );
      final vocabulary = VocabularyUseCases(
        owners: owners,
        vocabulary: DriftVocabularyRepository(database),
        generateId: nextId,
        nowUtc: now,
      );
      var loseAcknowledgement = true;
      final learning = LearningUseCases(
        owners: owners,
        repository: DriftLearningRepository(database),
        generateId: nextId,
        nowUtc: now,
        buildInfo: const AppBuildInfo(version: 'test', buildId: 'test'),
        onLocalMutation: () {
          if (loseAcknowledgement) {
            loseAcknowledgement = false;
            throw StateError('Synthetic failure after completion commit');
          }
        },
      );

      try {
        final category = (await tester.runAsync(
          () => vocabulary.createCategory('ชุดการเดินทาง'),
        ))!;
        await tester.runAsync(() async {
          final source = await vocabulary.createCategory('คำต้นฉบับ');
          await vocabulary.createWord(
            CreateWordCommand(
              categoryId: source.id,
              spelling: 'train',
              meaning: 'รถไฟ',
              partOfSpeech: 'noun',
            ),
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            themeMode: ThemeMode.system,
            darkTheme: M3Theme.darkTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: CrosswordScreen(
              vocabulary: vocabulary,
              learning: learning,
              expectedOwnerId: category.ownerId,
            ),
          ),
        );
        final firstRowSecondCell = find.byKey(
          const ValueKey('crossword-cell-1'),
        );
        await _waitFor(tester, firstRowSecondCell);
        final grid = tester.getRect(
          find.byKey(const ValueKey('crossword-grid')),
        );
        final clue = tester.getRect(
          find.byKey(const ValueKey('crossword-current-clue')),
        );
        final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
        expect(grid.top, greaterThan(appBarBottom));
        expect(grid.bottom, lessThan(640));
        expect(grid.bottom, lessThan(clue.top));
        expect(firstRowSecondCell.hitTestable(), findsOneWidget);
        expect(tester.getSize(firstRowSecondCell), const Size.square(48));
        final scrollBoard = find.byKey(
          const ValueKey('crossword-board-scroll'),
        );
        await tester.drag(scrollBoard, const Offset(-85, 0));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const ValueKey('crossword-grid'))).left,
          lessThan(grid.left),
        );
        await tester.drag(scrollBoard, const Offset(170, 0));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('crossword-letter-input')),
          findsNothing,
        );
        await _tap(tester, firstRowSecondCell);
        final theme = Theme.of(tester.element(firstRowSecondCell));
        expect(theme.brightness, Brightness.light);
        expect(theme.scaffoldBackgroundColor, const Color(0xFFFBFBFE));
        expect(theme.colorScheme.surface, const Color(0xFFFBFBFE));
        expect(theme.colorScheme.primary, const Color(0xFF3942AD));
        expect(theme.colorScheme.secondary, const Color(0xFF0E8176));
        expect(theme.colorScheme.tertiary, const Color(0xFFD98213));
        expect(theme.colorScheme.error, const Color(0xFFB3261E));
        expect(theme.colorScheme.onSurface, const Color(0xFF1F2441));
        tester.view.viewInsets = const FakeViewPadding(bottom: 290);
        await tester.pump();
        final input = find.byKey(const ValueKey('crossword-letter-input'));
        final field = tester.widget<TextField>(input);
        expect(field.keyboardType, TextInputType.text);
        expect(field.focusNode!.hasFocus, isTrue);
        await tester.enterText(input, '7');
        await tester.pump();
        expect(impacts, isEmpty);
        await tester.enterText(input, 'rain');
        await tester.pump();
        expect(impacts, hasLength(1));
        final checkAction = find.byKey(
          const ValueKey('crossword-check-button'),
        );
        expect(checkAction.hitTestable(), findsOneWidget);
        final checkRect = tester.getRect(checkAction);
        expect(checkRect.height, greaterThanOrEqualTo(48));
        expect(checkRect.bottom, lessThanOrEqualTo(350));

        final controller = field.controller!;
        expect(controller.text, 'N');
        tester.testTextInput.updateEditingValue(
          controller.value.copyWith(
            selection: const TextSelection.collapsed(offset: 1),
          ),
        );
        await tester.pump();
        await tester.enterText(input, '7');
        await tester.pump();
        expect(controller.text, 'N');
        await tester.enterText(input, 'n');
        await tester.pump();
        expect(impacts, hasLength(1));

        await tester.enterText(input, '');
        await tester.pump();
        expect(controller.text, isEmpty);
        await tester.enterText(input, 'n');
        await tester.pump();
        expect(impacts, hasLength(3));

        tester.view.resetViewInsets();
        await tester.pump();
        await _tap(tester, find.byKey(const ValueKey('crossword-cell-0')));
        await tester.enterText(input, 't');
        await tester.pump();
        expect(impacts, hasLength(4));
        expect(
          await tester.runAsync(
            () => learning.latestArcadeResult(
              expectedOwnerId: category.ownerId,
              game: ArcadeGame.crossword,
            ),
          ),
          isNull,
        );
        await _tap(tester, find.text('ตรวจตัวอักษร'));
        await _waitFor(tester, find.text('ลองบันทึกผลอีกครั้ง'));
        final checkedGrid = tester.getRect(
          find.byKey(const ValueKey('crossword-grid')),
        );
        expect(checkedGrid.top, greaterThan(appBarBottom));
        expect(checkedGrid.bottom, lessThan(640));
        final committedBeforeRetry = await tester.runAsync(
          () => learning.latestArcadeResult(
            expectedOwnerId: category.ownerId,
            game: ArcadeGame.crossword,
          ),
        );
        expect(committedBeforeRetry, isNotNull);
        await _tap(tester, find.text('ลองบันทึกผลอีกครั้ง'));
        await _waitFor(
          tester,
          find.text('ไขปริศนาครบทุกคำแล้ว · บันทึกผลแล้ว'),
        );
        final latest = await tester.runAsync(
          () => learning.latestArcadeResult(
            expectedOwnerId: category.ownerId,
            game: ArcadeGame.crossword,
          ),
        );
        expect(latest?.solved, 1);
        expect(latest?.total, 1);
        expect(latest, committedBeforeRetry);
        final rows = (await tester.runAsync(
          () => (database.select(
            database.learningSessions,
          )..where((row) => row.activityType.equals('arcadeCrossword'))).get(),
        ))!;
        expect(rows, hasLength(1));
        expect(rows.single.ownerId, category.ownerId);
        expect(rows.single.state, 'completed');
        expect(rows.single.score, isNull);
        final check = find.ancestor(
          of: find.text('ตรวจตัวอักษร'),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        );
        expect(tester.widget<FilledButton>(check).onPressed, isNull);
        await _tap(tester, find.text('เก็บคำ TRAIN'));
        await _tap(tester, find.text('ชุดการเดินทาง'));
        await _waitFor(tester, find.text('เก็บคำในคลังแล้ว'));

        final saved = (await tester.runAsync(
          () => (database.select(
            database.vocabularyWords,
          )..where((row) => row.categoryId.equals(category.id))).getSingle(),
        ))!;
        expect(saved.ownerId, category.ownerId);
        expect(saved.categoryId, category.id);
        expect(saved.spelling, 'train');
        expect(saved.meaning, 'รถไฟ');
        expect(tester.takeException(), isNull);

        // A new round resamples the real library, including the crossing word.
        await tester.runAsync(
          () => vocabulary.createWord(
            CreateWordCommand(
              categoryId: category.id,
              spelling: 'trail',
              meaning: 'เส้นทาง',
              partOfSpeech: 'noun',
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: CrosswordScreen(
              key: const ValueKey('crossing-round'),
              vocabulary: vocabulary,
              learning: learning,
              expectedOwnerId: category.ownerId,
            ),
          ),
        );
        await _waitFor(
          tester,
          find.byKey(const ValueKey('crossword-history-score')),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('crossword-history-score')),
              )
              .data,
          'ไขได้ 1 จาก 1 คำ',
        );
        await _tap(tester, find.widgetWithText(ChoiceChip, 'แนวตั้ง'));
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'แนวตั้ง'))
              .selected,
          isTrue,
        );
        await _tap(tester, find.widgetWithText(ChoiceChip, 'แนวนอน'));
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'แนวนอน'))
              .selected,
          isTrue,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: CrosswordScreen(
              vocabulary: vocabulary,
              learning: learning,
              expectedOwnerId: 'different-synthetic-owner',
            ),
          ),
        );
        await _waitFor(
          tester,
          find.text('อ่านคลังคำศัพท์ไม่สำเร็จ กรุณาเปิดเกมใหม่'),
        );
        expect(
          find.byKey(const ValueKey('crossword-letter-input')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('crossword-history-score')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(database.close);
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await _waitFor(tester, target, scroll: true);
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.tap(target.hitTestable().first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder target, {
  bool scroll = false,
}) async {
  for (var frame = 0; frame < 75; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (target.evaluate().isNotEmpty) return;
    if (!scroll) continue;
    final content = find.byKey(const ValueKey('crossword-content'));
    if (content.hitTestable().evaluate().isNotEmpty) {
      await tester.drag(content.hitTestable(), const Offset(0, -130));
    }
  }
  fail('Timed out waiting for $target');
}
