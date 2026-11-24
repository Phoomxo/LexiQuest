import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:vocab_learning_app/data/local/app_database.dart';

void main() {
  late Directory fixtureDirectory;
  late File file;

  setUp(() async {
    final build = await Directory('build').create(recursive: true);
    fixtureDirectory = await build.createTemp('feline-v27-');
    file = File('${fixtureDirectory.path}/old.sqlite');
    _withRaw(file, _createSyntheticV26);
  });

  tearDown(() async {
    for (final child in ['old.sqlite', 'fresh.sqlite']) {
      final database = File('${fixtureDirectory.path}/$child');
      if (await database.exists()) await database.delete();
    }
    await fixtureDirectory.delete();
  });

  test(
    'v26 owners and answers survive v27 without issuing old credits',
    () async {
      final oldTables = _withRaw(file, _tables);
      expect(oldTables, hasLength(38));
      final original = _withRaw(file, _preservedRows);
      final fresh = File('${fixtureDirectory.path}/fresh.sqlite');
      await _openAndClose(fresh);
      final newSchema = _withRaw(fresh, _felineSchema);
      expect(newSchema, hasLength(2));

      for (var opening = 0; opening < 2; opening++) {
        await _openAndClose(file);
        _withRaw(file, (database) {
          expect(_version(database), 27);
          expect(_tables(database), {...oldTables, 'feline_progress_events'});
          expect(_felineSchema(database), newSchema);
          expect(_preservedRows(database), original);
          expect(
            database.select('SELECT * FROM feline_progress_events'),
            isEmpty,
          );
          expect(database.select('PRAGMA foreign_key_check'), isEmpty);
        });
      }
    },
  );

  test(
    'v27 creation failure rolls back the table and version, then retries',
    () async {
      final original = _withRaw(file, _preservedRows);
      _withRaw(file, (database) {
        database.execute(
          'CREATE TABLE idx_feline_progress_owner_time (sentinel TEXT NOT NULL)',
        );
        database.execute(
          "INSERT INTO idx_feline_progress_owner_time VALUES ('keep')",
        );
      });

      await expectLater(
        _openAndClose(file),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains(
              'Unexpected definition for index idx_feline_progress_owner_time',
            ),
          ),
        ),
      );

      _withRaw(file, (database) {
        expect(_version(database), 26);
        expect(_tables(database), isNot(contains('feline_progress_events')));
        expect(_preservedRows(database), original);
        expect(
          database
              .select('SELECT sentinel FROM idx_feline_progress_owner_time')
              .single['sentinel'],
          'keep',
        );
        database.execute('DROP TABLE idx_feline_progress_owner_time');
      });
      await _openAndClose(file);
      _withRaw(file, (database) {
        expect(_version(database), 27);
        expect(_preservedRows(database), original);
        expect(database.select('PRAGMA foreign_key_check'), isEmpty);
      });
    },
  );

  test('v27 constrains kinds, review references and owner IDs', () async {
    await _openAndClose(file);
    _withRaw(file, (database) {
      const insert =
          'INSERT INTO feline_progress_events '
          '(id, owner_id, kind, reference_id, occurred_at_utc_ms) VALUES (?, ?, ?, ?, ?)';
      database.execute(insert, ['feed-a', 'owner-a', 'feed', null, 50]);
      database.execute(insert, ['brush-b', 'owner-b', 'brush', null, 51]);
      database.execute(insert, ['review-a', 'owner-a', 'review', 'old-a', 52]);
      for (final row in <List<Object?>>[
        ['duplicate', 'owner-b', 'review', 'old-a', 53],
        ['missing-ref', 'owner-a', 'review', null, 53],
        ['bad-ref', 'owner-a', 'brush', 'old-b', 53],
        ['bad-kind', 'owner-a', 'unknown', null, 53],
        ['bad-time', 'owner-a', 'feed', null, -1],
        ['bad-owner', 'owner-missing', 'feed', null, 53],
      ]) {
        expect(
          () => database.execute(insert, row),
          throwsA(isA<sqlite.SqliteException>()),
        );
      }
      expect(
        database.select('SELECT id FROM feline_progress_events'),
        hasLength(3),
      );
    });
  });

  test(
    'an opener that saw v26 accepts the other opener’s committed v27',
    () async {
      final pause = _PauseOpen();
      final delayed = AppDatabase(NativeDatabase(file).interceptWith(pause));
      final open = delayed.customSelect('PRAGMA user_version').getSingle();
      unawaited(open.then<void>((_) {}, onError: (Object _) {}));
      try {
        await pause.started.future;
        await _openAndClose(file);
        pause.release.complete();
        expect((await open).read<int>('user_version'), 27);
        expect(
          await delayed.select(delayed.felineProgressEvents).get(),
          isEmpty,
        );
      } finally {
        if (!pause.release.isCompleted) pause.release.complete();
        await delayed.close();
      }
    },
  );

  test(
    'a stale opener rejects a current stamp without the committed schema',
    () async {
      final pause = _PauseOpen();
      final delayed = AppDatabase(NativeDatabase(file).interceptWith(pause));
      final open = delayed.customSelect('SELECT 1').get();
      unawaited(open.then<void>((_) {}, onError: (Object _) {}));
      try {
        await pause.started.future;
        _withRaw(file, (db) => db.execute('PRAGMA user_version = 27'));
        pause.release.complete();
        await expectLater(
          open,
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'Unrecognized committed schema 27 layout',
            ),
          ),
        );
        expect(
          _withRaw(file, _tables),
          isNot(contains('feline_progress_events')),
        );
      } finally {
        if (!pause.release.isCompleted) pause.release.complete();
        await delayed.close();
      }
    },
  );
}

final class _PauseOpen extends QueryInterceptor {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_PausedMigrationUser(user, this));
}

final class _PausedMigrationUser implements QueryExecutorUser {
  const _PausedMigrationUser(this.user, this.pause);

  final QueryExecutorUser user;
  final _PauseOpen pause;

  @override
  int get schemaVersion => user.schemaVersion;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    pause.started.complete();
    await pause.release.future;
    await user.beforeOpen(executor, details);
  }
}

Future<void> _openAndClose(File file) async {
  final database = AppDatabase(NativeDatabase(file));
  try {
    await database.customSelect('PRAGMA user_version').getSingle();
  } finally {
    await database.close();
  }
}

T _withRaw<T>(File file, T Function(sqlite.Database) action) {
  final database = sqlite.sqlite3.open(file.path);
  try {
    database.execute('PRAGMA foreign_keys = ON');
    return action(database);
  } finally {
    database.close();
  }
}

void _createSyntheticV26(sqlite.Database database) {
  database.execute(
    File('test/fixtures/database/v12/schema.sql').readAsStringSync(),
  );
  // The v26 additions to the frozen v12 lineage.
  database.execute('''
    CREATE TABLE archived_v25_records (
      id TEXT NOT NULL PRIMARY KEY,
      owner_id TEXT NOT NULL REFERENCES local_owners(id),
      origin_owner_id TEXT NOT NULL,
      source_table TEXT NOT NULL,
      source_row_key TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      payload_blob BLOB
    );
    CREATE INDEX idx_archived_v25_owner ON archived_v25_records(owner_id, source_table, source_row_key);
    ALTER TABLE learning_sessions ADD COLUMN legacy_evidence_disposition TEXT;
    ALTER TABLE answer_attempts ADD COLUMN legacy_evidence_disposition TEXT;
    PRAGMA user_version = 26;
    ''');
  for (final (owner, suffix, active, occurredAt) in [
    ('owner-a', 'a', 1, 4102444800000),
    ('owner-b', 'b', 0, 11),
  ]) {
    database.execute(
      'INSERT INTO local_owners (id, created_at_utc_ms, is_active) VALUES (?, 1, ?)',
      [owner, active],
    );
    database.execute(
      '''
      INSERT INTO vocabulary_categories
        (id, owner_id, name, normalized_name, created_at_utc_ms, updated_at_utc_ms)
      VALUES (?, ?, 'Travel', 'travel', 1, 1)
      ''',
      ['category-$suffix', owner],
    );
    database.execute(
      '''
      INSERT INTO vocabulary_words (id, owner_id, category_id, spelling, normalized_spelling,
        meaning, normalized_meaning, part_of_speech, created_at_utc_ms, updated_at_utc_ms)
      VALUES (?, ?, ?, 'train', 'train', 'รถไฟ', 'รถไฟ', 'noun', 1, 1)
      ''',
      ['word-$suffix', owner, 'category-$suffix'],
    );
    database.execute(
      '''
      INSERT INTO learning_sessions (id, owner_id, activity_type, state,
        started_at_utc_ms, ended_at_utc_ms, correct_count, score, app_version, build_id)
      VALUES (?, ?, 'srsReview', 'completed', ?, ?, 1, 100, 'synthetic-v26', 'test')
      ''',
      ['review-$suffix', owner, occurredAt, occurredAt],
    );
    database.execute(
      '''
      INSERT INTO answer_attempts (id, owner_id, session_id, word_id,
        prompt_mode, is_correct, attempt_number, occurred_at_utc_ms)
      VALUES (?, ?, ?, ?, 'srsRecall', 1, 1, ?)
      ''',
      ['old-$suffix', owner, 'review-$suffix', 'word-$suffix', occurredAt],
    );
    database.execute(
      '''
      INSERT INTO reward_transactions (id, owner_id, idempotency_key,
        transaction_type, amount, catalog_version, source_event_id, occurred_at_utc_ms)
      VALUES (?, ?, ?, 'creditQuizCorrectV1', 1, 0, ?, ?)
      ''',
      [
        'coin:quiz:old-$suffix',
        owner,
        'creditQuizCorrectV1:old-$suffix',
        'old-$suffix',
        occurredAt,
      ],
    );
  }
}

int _version(sqlite.Database database) =>
    database.select('PRAGMA user_version').single['user_version'] as int;

Set<String> _tables(sqlite.Database database) => {
  for (final row in database.select(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT GLOB 'sqlite_*'",
  ))
    row['name'] as String,
};

List<Map<String, Object?>> _felineSchema(sqlite.Database database) => [
  for (final row in database.select(
    "SELECT type, name, sql FROM sqlite_master WHERE tbl_name = 'feline_progress_events' AND sql IS NOT NULL ORDER BY name",
  ))
    Map<String, Object?>.from(row),
];

Map<String, List<Map<String, Object?>>> _preservedRows(
  sqlite.Database database,
) => {
  for (final table in [
    'local_owners',
    'vocabulary_categories',
    'vocabulary_words',
    'learning_sessions',
    'answer_attempts',
    'reward_transactions',
    'archived_v25_records',
    'outbox_operations',
  ])
    table: [
      for (final row in database.select('SELECT * FROM $table ORDER BY rowid'))
        Map<String, Object?>.from(row),
    ],
};
