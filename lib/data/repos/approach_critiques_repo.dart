import 'package:drift/drift.dart';

import '../db/app_database.dart';

/// The approach critiques of the decision gates (SPEC-115 R5): one row per
/// item of a gate, replaced by a new run ("Criticar de novo").
class ApproachCritiquesRepo {
  ApproachCritiquesRepo(this._db);

  final AppDatabase _db;

  $ApproachCritiquesTable get _t => _db.approachCritiques;

  SimpleSelectStatement<$ApproachCritiquesTable, ApproachCritiqueRow> _of({
    required int workspaceId,
    required int? specId,
    required String gate,
    required String itemKey,
  }) => _db.select(_t)
    ..where(
      (c) =>
          c.workspaceId.equals(workspaceId) &
          c.gate.equals(gate) &
          c.itemKey.equals(itemKey) &
          (specId == null ? c.specId.isNull() : c.specId.equals(specId)),
    )
    ..orderBy([(c) => OrderingTerm.desc(c.updatedAt)])
    ..limit(1);

  /// The stored critique of the item, whatever its input.
  Future<ApproachCritiqueRow?> latest({
    required int workspaceId,
    required int? specId,
    required String gate,
    required String itemKey,
  }) => _of(
    workspaceId: workspaceId,
    specId: specId,
    gate: gate,
    itemKey: itemKey,
  ).getSingleOrNull();

  /// The stored critique of the item for exactly this input (R5).
  Future<ApproachCritiqueRow?> byHash({
    required int workspaceId,
    required int? specId,
    required String gate,
    required String itemKey,
    required String inputHash,
  }) async {
    final row = await latest(
      workspaceId: workspaceId,
      specId: specId,
      gate: gate,
      itemKey: itemKey,
    );
    return row != null && row.inputHash == inputHash ? row : null;
  }

  /// Every critique of a spec, newest first.
  Future<List<ApproachCritiqueRow>> ofSpec(int specId) =>
      (_db.select(_t)
            ..where((c) => c.specId.equals(specId))
            ..orderBy([(c) => OrderingTerm.desc(c.updatedAt)]))
          .get();

  /// Stores the critique of the item, replacing the one of before.
  Future<ApproachCritiqueRow> save({
    required int workspaceId,
    required int? specId,
    required String gate,
    required String itemKey,
    required String inputHash,
    required String data,
    required String provider,
    String? model,
    int tokens = 0,
  }) => _db.transaction(() async {
    final old = await latest(
      workspaceId: workspaceId,
      specId: specId,
      gate: gate,
      itemKey: itemKey,
    );
    final now = DateTime.now();
    if (old != null) {
      await (_db.delete(_t)..where(
            (c) =>
                c.workspaceId.equals(workspaceId) &
                c.gate.equals(gate) &
                c.itemKey.equals(itemKey) &
                (specId == null ? c.specId.isNull() : c.specId.equals(specId)),
          ))
          .go();
    }
    return _db
        .into(_t)
        .insertReturning(
          ApproachCritiquesCompanion.insert(
            workspaceId: workspaceId,
            specId: Value(specId),
            gate: gate,
            itemKey: itemKey,
            inputHash: inputHash,
            data: data,
            provider: provider,
            model: Value(model),
            tokens: Value(tokens),
            createdAt: Value(old?.createdAt ?? now),
            updatedAt: Value(now),
          ),
        );
  });

  /// Rewrites the JSON of a stored critique (R6: the ID registered in a
  /// risk), keeping its input hash.
  Future<void> updateData(int id, String data) =>
      (_db.update(_t)..where((c) => c.id.equals(id))).write(
        ApproachCritiquesCompanion(
          data: Value(data),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<int> delete(int id) =>
      (_db.delete(_t)..where((c) => c.id.equals(id))).go();
}
