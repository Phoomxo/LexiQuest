import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_learning_app/data/local/app_database.dart';
import 'package:vocab_learning_app/features/account_deletion/data/drift_account_snapshot.dart';
import 'package:vocab_learning_app/features/account_deletion/data/drift_local_account_deletion_gateway.dart';
import 'package:vocab_learning_app/features/account_deletion/domain/account_deletion_contracts.dart';
import 'package:vocab_learning_app/features/identity/data/drift_local_owner_repository.dart';
import 'package:vocab_learning_app/features/learning/application/learning_use_cases.dart';
import 'package:vocab_learning_app/features/learning/data/drift_learning_repository.dart';
import 'package:vocab_learning_app/features/learning/domain/arcade_result.dart';
import 'package:vocab_learning_app/features/progress/data/drift_progress_queries.dart';
import 'package:vocab_learning_app/runtime/app_build_info.dart';

void main() {
  test(
    'completed assisted games reopen, replay once, and stay out of scored evidence',
    () async {
      final dir = await Directory('build').createTemp('arcade-fixture-');
      final file = File('${dir.path}/synthetic.sqlite');
      var database = AppDatabase(NativeDatabase(file));
      var now = DateTime.utc(2026, 11, 25);
      const owner = 'local:synthetic-arcade';
      LearningUseCases learning() => LearningUseCases(
        owners: DriftLocalOwnerRepository(
          database,
          generateId: () => 'synthetic-arcade',
          nowUtc: () => now,
        ),
        repository: DriftLearningRepository(database),
        generateId: () => 'unused',
        nowUtc: () => now,
        buildInfo: const AppBuildInfo(version: 'test', buildId: 'test'),
      );
      try {
        var source = learning();
        Future<ArcadeResult> save(ArcadeGame game, String id, int count) =>
            source.completeArcade(
              expectedOwnerId: owner,
              game: game,
              attemptId: id,
              solved: count,
              total: count,
            );
        for (final game in ArcadeGame.values) {
          expect(
            await source.latestArcadeResult(expectedOwnerId: owner, game: game),
            isNull,
          );
          final first = await save(game, game.name, 3);
          now = now.add(const Duration(seconds: 1));
          final retries = await Future.wait([
            save(game, game.name, 3),
            save(game, game.name, 3),
          ]);
          expect(retries, everyElement(first));
          await expectLater(save(game, game.name, 4), throwsStateError);
        }
        await expectLater(
          source.completeArcade(
            expectedOwnerId: owner,
            game: ArcadeGame.crossword,
            attemptId: 'unfinished',
            solved: 1,
            total: 2,
          ),
          throwsArgumentError,
        );
        await database.close();
        database = AppDatabase(NativeDatabase(file));
        source = learning();
        final older = await source.latestArcadeResult(
          expectedOwnerId: owner,
          game: ArcadeGame.bossSpelling,
        );
        expect(older?.attemptId, 'bossSpelling');
        final latest = await save(ArcadeGame.bossSpelling, 'boss-second', 3);
        expect(
          await source.latestArcadeResult(
            expectedOwnerId: owner,
            game: ArcadeGame.bossSpelling,
          ),
          latest,
        );
        final crossword = await source.latestArcadeResult(
          expectedOwnerId: owner,
          game: ArcadeGame.crossword,
        );
        expect(crossword?.attemptId, 'crossword');
        await expectLater(
          source.latestArcadeResult(
            expectedOwnerId: 'other',
            game: ArcadeGame.crossword,
          ),
          throwsStateError,
        );
        await expectLater(
          source.finishSession('arcade:crossword', expectedOwnerId: owner),
          throwsStateError,
        );
        final progress = await DriftProgressQueries(
          database,
        ).load(ownerId: owner, nowUtc: now);
        expect(progress.recentSessions, isEmpty);
        expect(progress.sampleSize, 0);
        expect(progress.totalXp, 0);
        expect(
          await database.select(database.learningSessions).get(),
          hasLength(ArcadeGame.values.length + 1),
        );
        expect(await database.select(database.answerAttempts).get(), isEmpty);
        expect(await database.select(database.srsStates).get(), isEmpty);
        expect(await database.select(database.outboxOperations).get(), isEmpty);

        final snapshots = DriftAccountSnapshotBuilder(
          database,
          nowUtc: () => now,
        );
        final snapshot = await snapshots.build(ownerId: owner);
        final export =
            jsonDecode(utf8.decode(snapshot.bytes)) as Map<String, dynamic>;
        expect(
          export['data']['learning_sessions'],
          hasLength(ArcadeGame.values.length + 1),
        );
        final foreign = await snapshots.build(ownerId: 'other');
        expect(
          jsonDecode(utf8.decode(foreign.bytes))['data']['learning_sessions'],
          isEmpty,
        );
        await source.owners.bindFirebaseUid(owner, 'synthetic-uid');
        await DriftLocalAccountDeletionGateway(
          database,
          nowUtc: () => now,
          purgeOwnerSecret: ({required ownerId, required firebaseUid}) async {
            expect(ownerId, owner);
            expect(firebaseUid, 'synthetic-uid');
          },
        ).deleteAfterCloud(
          ownerId: owner,
          cloudReceipt: CloudDeletionReceipt(
            receiptId: 'synthetic-receipt',
            ownerId: owner,
            firebaseUid: 'synthetic-uid',
            idempotencyKey: 'synthetic-delete',
            completedAtUtc: now,
          ),
        );
        expect(await database.select(database.learningSessions).get(), isEmpty);
      } finally {
        await database.close();
        if (await file.exists()) await file.delete();
        await dir.delete();
      }
    },
  );
}
