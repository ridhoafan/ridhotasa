import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';

class CreateChannelResult {
  const CreateChannelResult({
    required this.name,
    required this.kind,
    required this.icon,
  });

  final String name;
  final String kind;
  final String icon;
}

const List<({String key, IconData icon, String label})> kSpaceIconChoices = [
  (key: 'chat_bubble', icon: Icons.chat_bubble_outline_rounded, label: 'Obrolan'),
  (key: 'favorite', icon: Icons.favorite_border_rounded, label: 'Sayang'),
  (key: 'movie', icon: Icons.movie_outlined, label: 'Nobar'),
  (key: 'photo_album', icon: Icons.photo_library_outlined, label: 'Foto'),
  (key: 'restaurant', icon: Icons.restaurant_outlined, label: 'Kuliner'),
  (key: 'flight', icon: Icons.flight_takeoff_rounded, label: 'Liburan'),
  (key: 'music_note', icon: Icons.music_note_rounded, label: 'Lagu'),
  (key: 'auto_awesome', icon: Icons.auto_awesome_outlined, label: 'Wishlist'),
];

IconData iconDataForChannel(String iconKey, String kind) {
  for (final choice in kSpaceIconChoices) {
    if (choice.key == iconKey) return choice.icon;
  }
  return switch (kind) {
    'watchlist' => Icons.movie_outlined,
    'memories' => Icons.photo_library_outlined,
    _ => Icons.tag_rounded,
  };
}

/// Modal dialog for creating or renaming a custom space/channel.
class CreateChannelDialog extends StatefulWidget {
  const CreateChannelDialog({
    super.key,
    this.initialName = '',
    this.initialKind = 'chat',
    this.initialIcon = 'chat_bubble',
    this.isEditing = false,
  });

  final String initialName;
  final String initialKind;
  final String initialIcon;
  final bool isEditing;

  @override
  State<CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<CreateChannelDialog> {
  late final TextEditingController _nameController;
  late String _kind;
  late String _icon;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _kind = widget.initialKind;
    _icon = widget.initialIcon;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return AlertDialog(
      title: Text(
        widget.isEditing ? 'Ubah Nama Ruang' : AppCopy.createSpaceTitle,
        style: t.titleMd,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Nama ruang',
                  hintText: AppCopy.createSpaceHint,
                ),
                onSubmitted: (_) => _submit(),
              ),
              if (!widget.isEditing) ...[
                SizedBox(height: s.md),
                Text('Jenis ruang', style: t.labelSm),
                SizedBox(height: s.xs),
                Wrap(
                  spacing: s.xs,
                  runSpacing: s.xs,
                  children: [
                    _KindChip(
                      label: 'Obrolan',
                      selected: _kind == 'chat',
                      onTap: () => setState(() => _kind = 'chat'),
                    ),
                    _KindChip(
                      label: 'Watchlist',
                      selected: _kind == 'watchlist',
                      onTap: () => setState(() => _kind = 'watchlist'),
                    ),
                    _KindChip(
                      label: 'Memori',
                      selected: _kind == 'memories',
                      onTap: () => setState(() => _kind = 'memories'),
                    ),
                  ],
                ),
              ],
              SizedBox(height: s.md),
              Text('Pilih ikon', style: t.labelSm),
              SizedBox(height: s.xs),
              Wrap(
                spacing: s.xs,
                runSpacing: s.xs,
                children: kSpaceIconChoices.map((choice) {
                  final selected = _icon == choice.key;
                  return Tooltip(
                    message: choice.label,
                    child: InkWell(
                      borderRadius: s.radiusMd,
                      onTap: () => setState(() => _icon = choice.key),
                      child: Container(
                        width: s.minTouchTarget,
                        height: s.minTouchTarget,
                        decoration: BoxDecoration(
                          color: selected ? c.accentSoft : c.bgCanvas,
                          borderRadius: s.radiusMd,
                          border: Border.all(
                            color: selected ? c.accentPrimary : c.borderHairline,
                          ),
                        ),
                        child: Icon(
                          choice.icon,
                          size: 20,
                          color: selected ? c.accentPrimary : c.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.isEditing ? 'Simpan' : 'Buat Ruang'),
        ),
      ],
    );
  }

  void _submit() {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(
      CreateChannelResult(name: trimmed, kind: _kind, icon: _icon),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: c.accentSoft,
      backgroundColor: c.bgCanvas,
      side: BorderSide(
        color: selected ? c.accentPrimary : c.borderHairline,
      ),
      labelStyle: t.labelSm.copyWith(
        color: selected ? c.accentPrimary : c.textSecondary,
      ),
      shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
    );
  }
}
