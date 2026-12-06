import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stax/data/local/app_database.dart';
import 'package:stax/data/local/daos/unique_name.dart';

import '../../../state/database_providers.dart';
import '../../../state/transaction_providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/category_icon_bubble.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/pressable_scale.dart';
import '../../widgets/swatch_icon_pickers.dart';
import '../../theme/motion.dart';

/// Tags screen, reached from Settings: browse, create, edit and delete
/// tags. Unlike CategoriesScreen there's no reassign-before-delete guard -
/// transaction_tags rows cascade-delete with the tag (tables.dart), so
/// deleting a tag just quietly untags whatever it was on.
class TagsScreen extends ConsumerWidget {
  const TagsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final tagsAsync = ref.watch(tagsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Tags')),
      body: SafeArea(
        child: tagsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(
            child: Text(
              'Could not load tags',
              style: TextStyle(color: colors.crit),
            ),
          ),
          data: (tags) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              children: [
                if (tags.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'No tags yet',
                        style: TextStyle(
                          color: colors.ink3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < tags.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        color: colors.line2,
                        indent: 16,
                        endIndent: 16,
                      ),
                    _TagRow(
                      tag: tags[i],
                      onTap: () => openTagSheet(context, editing: tags[i]),
                    ),
                  ],
                const SizedBox(height: 12),
                _AddTagButton(onTap: () => openTagSheet(context)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Opens the create/edit sheet and returns the saved tag's id, or null if
/// the sheet was dismissed without saving - callers that only manage tags
/// (this screen) can ignore the result; AddScreen's inline "+ New tag" uses
/// it to select the tag it just created.
Future<int?> openTagSheet(BuildContext context, {Tag? editing}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => TagFormSheet(editing: editing),
  );
}

class _TagRow extends StatelessWidget {
  final Tag tag;
  final VoidCallback onTap;

  const _TagRow({required this.tag, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = colorFromHex(tag.color) ?? colors.categories.other;
    return ListTile(
      key: ValueKey('tag-row-${tag.id}'),
      onTap: onTap,
      leading: CategoryIconBubble(icon: Icons.sell_rounded, color: color),
      title: Text(
        tag.name,
        style: TextStyle(fontWeight: FontWeight.w700, color: colors.ink),
      ),
    );
  }
}

class _AddTagButton extends StatelessWidget {
  final VoidCallback onTap;

  const _AddTagButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const ValueKey('tag-add-btn'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.brand, width: 1.5),
            ),
            child: Center(
              child: Text(
                '+ Add tag',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: colors.brand,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Create (name/color) or edit an existing tag, backed directly by
/// [TagRepository]. Pops with the saved tag's id on success, so a caller
/// that just created a tag inline (AddScreen) can select it immediately.
class TagFormSheet extends ConsumerStatefulWidget {
  final Tag? editing;

  const TagFormSheet({super.key, this.editing});

  @override
  ConsumerState<TagFormSheet> createState() => _TagFormSheetState();
}

class _TagFormSheetState extends ConsumerState<TagFormSheet> {
  late final TextEditingController _nameController;
  late Color _color;
  bool _colorInitialized = false;
  bool _saving = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.editing?.name ?? '');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Deferred from initState, same reason as CategoryFormSheet's: reading
    // the app palette needs context.colors, not yet safe there.
    if (_colorInitialized) return;
    _colorInitialized = true;
    final editing = widget.editing;
    final colors = context.colors;
    _color = editing != null
        ? (colorFromHex(editing.color) ?? colors.categories.swatches.first)
        : colors.categories.swatches.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    Haptics.warning();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Enter a tag name');
      return;
    }

    setState(() => _saving = true);
    int savedId;
    try {
      final repo = ref.read(tagRepositoryProvider);
      if (_isEditing) {
        savedId = widget.editing!.id;
        await repo.updateTagUnique(
          savedId,
          TagsCompanion(name: Value(name), color: Value(colorToHex(_color))),
        );
      } else {
        savedId = await repo.createUnique(
          TagsCompanion.insert(name: name, color: colorToHex(_color)),
        );
      }
    } on DuplicateNameException catch (e) {
      _showMessage(e.message);
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.success();
    Navigator.of(context).pop(savedId);
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;

    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this tag?',
      message:
          'It will be removed from any transactions it\'s attached to. This cannot be undone.',
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(tagRepositoryProvider).deleteTag(editing.id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Haptics.medium();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = _isEditing ? 'Edit tag' : 'Add tag';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 18),
              Text('NAME', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('tag-name-field'),
                controller: _nameController,
                autofocus: !_isEditing,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
                decoration: const InputDecoration(hintText: 'e.g. Work'),
              ),
              const SizedBox(height: 16),
              Text('COLOR', style: _sectionLabelStyle(colors)),
              const SizedBox(height: 8),
              ColorSwatchPicker(
                swatches: colors.categories.swatches,
                selected: _color,
                onSelected: (c) => setState(() => _color = c),
              ),
              const SizedBox(height: 20),
              PressableScale(
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: colors.brand,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: const ValueKey('tag-save-btn'),
                      onTap: _saving ? null : _save,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Center(
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.brandOn,
                                  ),
                                )
                              : Text(
                                  _isEditing ? 'Save changes' : 'Add tag',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: colors.brandOn,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                Center(
                  child: GestureDetector(
                    key: const ValueKey('tag-delete-link'),
                    onTap: _saving ? null : _delete,
                    child: Text(
                      'Delete tag',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.crit,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _sectionLabelStyle(StaxColors colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.4,
  color: colors.ink3,
);
