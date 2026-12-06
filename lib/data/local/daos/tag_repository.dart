import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';
import 'unique_name.dart';

part 'tag_repository.g.dart';

/// CRUD for [Tags] plus the M:N link to [Transactions] via
/// [TransactionTags]. Deleting a tag (or a transaction) cascades its link
/// rows automatically (see tables.dart's onDelete: cascade on both FKs), so
/// unlike CategoryRepository this needs no reassign-before-delete guard.
@DriftAccessor(tables: [Tags, TransactionTags])
class TagRepository extends DatabaseAccessor<AppDatabase>
    with _$TagRepositoryMixin {
  TagRepository(super.db);

  Future<int> create(TagsCompanion entry) => into(tags).insert(entry);

  Future<Tag?> getById(int id) =>
      (select(tags)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<Tag>> getAll() =>
      (select(tags)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();

  Stream<List<Tag>> watchAll() =>
      (select(tags)..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();

  Future<int> updateTag(int id, TagsCompanion entry) =>
      (update(tags)..where((t) => t.id.equals(id))).write(entry);

  /// [create] that refuses a name another tag already uses (ignoring case and
  /// surrounding whitespace). The plain [create] stays unchecked for restore.
  Future<int> createUnique(TagsCompanion entry) => transaction(() async {
    await _requireFreeName(entry.name.value);
    return create(entry);
  });

  /// [updateTag] that refuses a *changed* name another tag already uses; a
  /// legacy duplicate can still be edited without renaming it.
  Future<int> updateTagUnique(int id, TagsCompanion entry) =>
      transaction(() async {
        if (entry.name.present) {
          final current = await getById(id);
          if (current != null &&
              nameKey(entry.name.value) != nameKey(current.name)) {
            await _requireFreeName(entry.name.value);
          }
        }
        return updateTag(id, entry);
      });

  Future<void> _requireFreeName(String name) async {
    final key = nameKey(name);
    if ((await getAll()).any((t) => nameKey(t.name) == key)) {
      throw DuplicateNameException('tag', name.trim());
    }
  }

  Future<int> deleteTag(int id) =>
      (delete(tags)..where((t) => t.id.equals(id))).go();

  /// Tags attached to [transactionId], name-ordered - prefills the tag
  /// chips when opening an existing transaction for edit.
  Future<List<Tag>> tagsForTransaction(int transactionId) async {
    final query =
        select(tags).join([
            innerJoin(
              transactionTags,
              transactionTags.tagId.equalsExp(tags.id),
            ),
          ])
          ..where(transactionTags.transactionId.equals(transactionId))
          ..orderBy([OrderingTerm.asc(tags.name)]);
    final rows = await query.get();
    return [for (final row in rows) row.readTable(tags)];
  }

  /// Every (transactionId, tagId) link - lets callers build a
  /// transactionId -> tags map for a whole list in one shot instead of one
  /// query per row (see transactionTagLinksProvider).
  Stream<List<TransactionTag>> watchAllLinks() =>
      select(transactionTags).watch();

  /// Replaces every tag on [transactionId] with exactly [tagIds]: clears the
  /// existing links then inserts the new set, so callers don't have to diff
  /// old vs new themselves. Runs in one transaction so a failure partway
  /// through can't leave a half-updated tag set.
  Future<void> setTagsForTransaction(int transactionId, List<int> tagIds) {
    return transaction(() async {
      await (delete(
        transactionTags,
      )..where((t) => t.transactionId.equals(transactionId))).go();
      if (tagIds.isEmpty) return;
      await batch((batch) {
        batch.insertAll(transactionTags, [
          for (final tagId in tagIds.toSet())
            TransactionTagsCompanion.insert(
              transactionId: transactionId,
              tagId: tagId,
            ),
        ]);
      });
    });
  }
}
