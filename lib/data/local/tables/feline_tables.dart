import 'package:drift/drift.dart';

import 'identity_tables.dart';

class FelineProgressEvents extends Table {
  TextColumn get id => text()();
  TextColumn get ownerId => text().references(LocalOwners, #id)();
  TextColumn get kind => text()();
  TextColumn get referenceId => text().nullable()();
  IntColumn get occurredAtUtcMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {referenceId},
  ];

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('feed', 'brush', 'review'))",
    "CHECK ((kind = 'review' AND reference_id IS NOT NULL AND "
        "length(trim(reference_id)) > 0) OR "
        "(kind IN ('feed', 'brush') AND reference_id IS NULL))",
    'CHECK (occurred_at_utc_ms >= 0)',
  ];
}
