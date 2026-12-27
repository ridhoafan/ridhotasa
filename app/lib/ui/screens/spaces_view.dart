import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// Shared `# watchlist` space with status filters, star ratings, and
/// 1-tap **"Tonton Bareng"** launcher into Ruang Berdua Watch-Sync.
class WatchlistView extends StatefulWidget {
  const WatchlistView({
    super.key,
    required this.items,
    required this.onAddItem,
    required this.onUpdateStatus,
    required this.onDeleteItem,
    required this.onStartWatchSync,
  });

  final List<WatchlistItem> items;
  final Future<void> Function({
    required String title,
    required String sourceKind,
    required String sourceUrl,
    required String note,
  }) onAddItem;
  final Future<void> Function(int id, {String? status, int? rating})
      onUpdateStatus;
  final Future<void> Function(int id) onDeleteItem;
  final ValueChanged<WatchlistItem> onStartWatchSync;

  @override
  State<WatchlistView> createState() => _WatchlistViewState();
}

class _WatchlistViewState extends State<WatchlistView> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    final filtered = _filter == 'all'
        ? widget.items
        : widget.items.where((i) => i.status == _filter).toList(growable: false);

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.xs),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: 'Semua',
                        selected: _filter == 'all',
                        onTap: () => setState(() => _filter = 'all'),
                      ),
                      SizedBox(width: s.xs),
                      _FilterPill(
                        label: 'Mau ditonton',
                        selected: _filter == 'to_watch',
                        onTap: () => setState(() => _filter = 'to_watch'),
                      ),
                      SizedBox(width: s.xs),
                      _FilterPill(
                        label: 'Lagi nonton',
                        selected: _filter == 'watching',
                        onTap: () => setState(() => _filter = 'watching'),
                      ),
                      SizedBox(width: s.xs),
                      _FilterPill(
                        label: 'Selesai',
                        selected: _filter == 'watched',
                        onTap: () => setState(() => _filter = 'watched'),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: s.xs),
              FilledButton.icon(
                onPressed: () => _openAddDialog(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah'),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: filtered.isEmpty
              ? CuteEmptyIllustration(
                  kind: EmptyMascotKind.watchlist,
                  message: AppCopy.emptyWatchlist,
                  actionLabel: 'Tambah Tontonan',
                  onAction: () => _openAddDialog(context),
                )
              : ListView.separated(
                  padding: EdgeInsets.symmetric(vertical: s.xs),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: s.md,
                        vertical: s.sm,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: s.radiusMd,
                            ),
                            child: Icon(
                              item.sourceKind == 'youtube'
                                  ? Icons.play_circle_outline_rounded
                                  : Icons.movie_outlined,
                              color: c.accentPrimary,
                            ),
                          ),
                          SizedBox(width: s.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.title, style: t.titleSm),
                                if (item.note.isNotEmpty) ...[
                                  SizedBox(height: 2),
                                  Text(item.note, style: t.bodySm),
                                ],
                                SizedBox(height: s.xs),
                                Wrap(
                                  spacing: s.xs,
                                  runSpacing: s.xs,
                                  children: [
                                    _StatusTag(status: item.status),
                                    if (item.sourceKind.isNotEmpty)
                                      Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: s.xs,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.bgSurface,
                                          borderRadius: s.radiusPill,
                                          border: Border.all(
                                            color: c.borderHairline,
                                          ),
                                        ),
                                        child: Text(
                                          item.sourceKind,
                                          style: t.overline,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: s.xs),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => widget.onStartWatchSync(item),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: const Text('Nobar'),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Tandai selesai',
                                    onPressed: () => widget.onUpdateStatus(
                                      item.id,
                                      status: item.status == 'watched'
                                          ? 'to_watch'
                                          : 'watched',
                                    ),
                                    icon: Icon(
                                      item.status == 'watched'
                                          ? Icons.check_circle_rounded
                                          : Icons.check_circle_outline_rounded,
                                      color: item.status == 'watched'
                                          ? c.statusOnline
                                          : c.textSecondary,
                                      size: 20,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Hapus dari daftar',
                                    onPressed: () =>
                                        widget.onDeleteItem(item.id),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openAddDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var sourceKind = 'youtube';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text('Tambah ke Watchlist', style: ctx.text.titleMd),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Judul film / video',
                        hintText: 'mis. Spirited Away',
                      ),
                    ),
                    SizedBox(height: ctx.space.sm),
                    DropdownButtonFormField<String>(
                      value: sourceKind,
                      decoration: const InputDecoration(labelText: 'Sumber'),
                      items: const [
                        DropdownMenuItem(
                          value: 'youtube',
                          child: Text('YouTube Sync'),
                        ),
                        DropdownMenuItem(
                          value: 'local',
                          child: Text('File Lokal'),
                        ),
                        DropdownMenuItem(
                          value: 'stream',
                          child: Text('Share Layar'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setLocal(() => sourceKind = v);
                      },
                    ),
                    SizedBox(height: ctx.space.sm),
                    TextField(
                      controller: urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Link YouTube / catatan sumber (opsional)',
                      ),
                    ),
                    SizedBox(height: ctx.space.sm),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Catatan manis (opsional)',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );

    if (ok == true && titleCtrl.text.trim().isNotEmpty) {
      await widget.onAddItem(
        title: titleCtrl.text.trim(),
        sourceKind: sourceKind,
        sourceUrl: urlCtrl.text.trim(),
        note: noteCtrl.text.trim(),
      );
    }
    titleCtrl.dispose();
    urlCtrl.dispose();
    noteCtrl.dispose();
  }
}

/// `# memori` photo/moment vault + Locket preview banner.
class MemoriesView extends StatelessWidget {
  const MemoriesView({
    super.key,
    required this.moments,
    required this.widgetSnapshot,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onAddMoment,
    required this.onOpenLocket,
  });

  final List<Message> moments;
  final WidgetSnapshotResponse? widgetSnapshot;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final Future<void> Function(File file, String caption) onAddMoment;
  final VoidCallback onOpenLocket;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final locket = widgetSnapshot?.locketPhoto;

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        // Locket Home Screen Widget Preview Strip
        Container(
          padding: EdgeInsets.all(s.sm),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: s.radiusLg,
            border: Border.all(color: c.borderHairline),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: s.radiusMd,
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: locket != null
                      ? Image.network(
                          resolveMediaUrl(locket.thumbUrl ?? locket.url),
                          headers: mediaHeaders,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const CuteGiftMascot(size: 52),
                        )
                      : ColoredBox(
                          color: c.bgCanvas,
                          child: const Center(
                            child: MochiKopiPair(width: 64, height: 48),
                          ),
                        ),
                ),
              ),
              SizedBox(width: s.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Locket Layar Depan', style: t.titleSm),
                    SizedBox(height: 2),
                    Text(
                      locket != null && locket.caption.isNotEmpty
                          ? '\u201C${locket.caption}\u201D'
                          : AppCopy.emptyLocketText,
                      style: t.bodySm,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              SizedBox(width: s.xs),
              FilledButton(
                onPressed: onOpenLocket,
                child: const Text('Kirim'),
              ),
            ],
          ),
        ),
        SizedBox(height: s.md),

        Row(
          children: [
            Expanded(child: Text('Album Memori Berdua', style: t.displayMd)),
            OutlinedButton.icon(
              onPressed: () => _pickMoment(context),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Simpan Momen'),
            ),
          ],
        ),
        SizedBox(height: s.md),

        if (moments.isEmpty)
          CuteEmptyIllustration(
            kind: EmptyMascotKind.memories,
            message: AppCopy.emptyMemori,
            actionLabel: 'Simpan Momen Pertama',
            onAction: () => _pickMoment(context),
          )
        else
          ...moments.map((m) {
            final dateLabel = m.createdAt > 0
                ? DateFormat('d MMM yyyy').format(
                    DateTime.fromMillisecondsSinceEpoch(m.createdAt),
                  )
                : '';
            return Padding(
              padding: EdgeInsets.only(bottom: s.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dateLabel, style: t.overline),
                  SizedBox(height: s.xs),
                  if (m.media != null)
                    ClipRRect(
                      borderRadius: s.radiusMd,
                      child: AspectRatio(
                        aspectRatio: 16 / 10,
                        child: Image.network(
                          resolveMediaUrl(m.media!.url),
                          headers: mediaHeaders,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  if (m.body.isNotEmpty) ...[
                    SizedBox(height: s.xs),
                    Text(m.body, style: t.bodyMd),
                  ],
                  SizedBox(height: s.sm),
                  const Divider(),
                ],
              ),
            );
          }),
      ],
    );
  }

  Future<void> _pickMoment(BuildContext context) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      imageQuality: 90,
    );
    if (picked == null || !context.mounted) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cerita momen ini', style: ctx.text.titleMd),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Tulis sedikit kenangan biar inget terus...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await onAddMoment(File(picked.path), ctrl.text.trim());
    }
    ctrl.dispose();
  }
}

/// Shared Date Ideas / Next Meetup Checklist.
class ChecklistView extends StatefulWidget {
  const ChecklistView({
    super.key,
    required this.items,
    required this.onAdd,
    required this.onToggle,
    required this.onDelete,
  });

  final List<ChecklistItem> items;
  final Future<void> Function(String title) onAdd;
  final Future<void> Function(int id, bool isDone) onToggle;
  final Future<void> Function(int id) onDelete;

  @override
  State<ChecklistView> createState() => _ChecklistViewState();
}

class _ChecklistViewState extends State<ChecklistView> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    await widget.onAdd(text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.all(s.md),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: const InputDecoration(
                    hintText: 'Tambah ide kencan / hal bareng nanti...',
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
              SizedBox(width: s.xs),
              FilledButton(
                onPressed: _submit,
                child: const Text('Tambah'),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: widget.items.isEmpty
              ? const CuteEmptyIllustration(
                  kind: EmptyMascotKind.checklist,
                  message: AppCopy.emptyChecklist,
                )
              : ListView.separated(
                  itemCount: widget.items.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final item = widget.items[index];
                    return ListTile(
                      contentPadding: EdgeInsets.symmetric(horizontal: s.md),
                      leading: Checkbox(
                        value: item.isDone,
                        activeColor: c.accentPrimary,
                        onChanged: (v) => widget.onToggle(item.id, v ?? false),
                      ),
                      title: Text(
                        item.title,
                        style: t.bodyMd.copyWith(
                          decoration: item.isDone
                              ? TextDecoration.lineThrough
                              : null,
                          color: item.isDone ? c.textMuted : c.textPrimary,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Hapus item',
                        onPressed: () => widget.onDelete(item.id),
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
      backgroundColor: c.bgSurface,
      side: BorderSide(color: selected ? c.accentPrimary : c.borderHairline),
      labelStyle: t.labelSm.copyWith(
        color: selected ? c.accentPrimary : c.textSecondary,
      ),
      shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
    );
  }
}

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    final (label, color) = switch (status) {
      'watching' => ('Lagi ditonton', c.accentPrimary),
      'watched' => ('Sudah selesai', c.statusOnline),
      _ => ('Mau ditonton', c.textSecondary),
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: s.radiusPill,
      ),
      child: Text(label, style: t.overline.copyWith(color: color)),
    );
  }
}
