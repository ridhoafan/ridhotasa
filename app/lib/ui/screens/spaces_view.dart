import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../platform/bereal_camera_bridge.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/bereal_photo_card.dart';
import '../widgets/bereal_preview_screen.dart';
import '../widgets/ldr_delights_widgets.dart';
import '../widgets/locket_streak_card.dart';
import '../widgets/photo_editor_screen.dart';
import '../widgets/photo_lightbox.dart';

/// Shared `# watchlist` space with status filters and 1-tap "Nobar" launcher.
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
                          Icon(
                            item.sourceKind == 'youtube'
                                ? Icons.play_circle_outline_rounded
                                : Icons.movie_outlined,
                            color: c.accentPrimary,
                            size: 24,
                          ),
                          SizedBox(width: s.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.title, style: t.titleSm),
                                if (item.note.isNotEmpty) ...[
                                  SizedBox(height: s.xxs / 2),
                                  Text(item.note, style: t.bodySm),
                                ],
                                SizedBox(height: s.xs),
                                Text(
                                  '${_statusLabel(item.status)} \u00B7 ${item.sourceKind}',
                                  style: t.overline.copyWith(
                                    color: item.status == 'watched'
                                        ? c.statusOnline
                                        : c.textSecondary,
                                  ),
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

  static String _statusLabel(String status) {
    return switch (status) {
      'watching' => 'Lagi ditonton',
      'watched' => 'Sudah selesai',
      _ => 'Mau ditonton',
    };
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

/// Permanent `# memori` + Album Collections + Locket Hub + Locket History Gallery.
class MemoriesView extends StatelessWidget {
  const MemoriesView({
    super.key,
    required this.moments,
    required this.albums,
    required this.selectedAlbumId,
    required this.sortOrder,
    required this.locketHistory,
    required this.widgetSnapshot,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onSelectAlbum,
    required this.onChangeSort,
    required this.onCreateAlbum,
    required this.onDeleteAlbum,
    required this.onMoveToAlbum,
    required this.onAddMoment,
    required this.onOpenLocket,
    this.selfUserId = 1,
    this.partnerName = 'Pasanganmu',
    this.onStreakNudge,
    this.beRealCamera,
    this.onSendBeRealPrompt,
  });

  final List<Message> moments;
  final List<MemoryAlbum> albums;
  final int? selectedAlbumId;
  final String sortOrder;
  final List<LocketHistoryItem> locketHistory;
  final WidgetSnapshotResponse? widgetSnapshot;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final ValueChanged<int?> onSelectAlbum;
  final ValueChanged<String> onChangeSort;
  final Future<void> Function(String title) onCreateAlbum;
  final Future<void> Function(int albumId) onDeleteAlbum;
  final Future<void> Function(int messageId, int? albumId) onMoveToAlbum;
  final Future<void> Function(
    File file,
    String caption, {
    File? secondaryFile,
    int? albumId,
  }) onAddMoment;
  final VoidCallback onOpenLocket;
  final int selfUserId;
  final String partnerName;
  final Future<void> Function()? onStreakNudge;
  final BeRealCameraBridge? beRealCamera;
  final Future<void> Function()? onSendBeRealPrompt;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final locket = widgetSnapshot?.locketPhoto;
    final streak = widgetSnapshot?.locketStreak ?? LocketStreak.empty;

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        // 0. Interactive Locket Streak ("Api Hangat Kopi & Mochi")
        LocketStreakCard(
          streak: streak,
          selfUserId: selfUserId,
          partnerName: partnerName,
          onSnapLocket: onOpenLocket,
          onNudgePartner: onStreakNudge ?? () async {},
        ),
        SizedBox(height: s.md),

        // 1. Locket Hub (Polaroid Header + 1-tap "Jepret Locket")
        Container(
          padding: EdgeInsets.all(s.md),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: s.radiusLg,
            border: Border.all(color: c.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: locket == null
                        ? null
                        : () => PhotoLightbox.show(
                              context,
                              headers: mediaHeaders,
                              items: [
                                LightboxPhotoItem(
                                  url: resolveMediaUrl(locket.url),
                                  secondaryUrl: locket.secondaryUrl != null &&
                                          locket.secondaryUrl!.isNotEmpty
                                      ? resolveMediaUrl(locket.secondaryUrl!)
                                      : null,
                                  caption: locket.caption,
                                  subtitle: locket.sentAt > 0
                                      ? 'Locket · ${DateFormat('d MMM yyyy, HH:mm').format(DateTime.fromMillisecondsSinceEpoch(locket.sentAt))}'
                                      : 'Locket Layar Depan',
                                ),
                              ],
                            ),
                    child: ClipRRect(
                      borderRadius: s.radiusMd,
                      child: SizedBox(
                        width: 72,
                        height: 72,
                        child: locket != null
                            ? Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.network(
                                    resolveMediaUrl(
                                      locket.thumbUrl ?? locket.url,
                                    ),
                                    headers: mediaHeaders,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const CuteGiftMascot(size: 52),
                                  ),
                                  if (locket.secondaryUrl != null &&
                                      locket.secondaryUrl!.isNotEmpty)
                                    Positioned(
                                      left: 4,
                                      top: 4,
                                      child: Container(
                                        width: 24,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(5),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(3.5),
                                          child: Image.network(
                                            resolveMediaUrl(
                                              locket.secondaryThumbUrl ??
                                                  locket.secondaryUrl!,
                                            ),
                                            headers: mediaHeaders,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              )
                            : ColoredBox(
                                color: c.bgCanvas,
                                child: const Center(
                                  child: MochiKopiPair(width: 64, height: 48),
                                ),
                              ),
                      ),
                    ),
                  ),
                  SizedBox(width: s.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Locket Layar Depan', style: t.titleSm),
                        SizedBox(height: s.xxs),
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
                  FilledButton.icon(
                    onPressed: onOpenLocket,
                    icon: const Icon(Icons.camera_alt_rounded, size: 16),
                    label: const Text('Jepret'),
                  ),
                ],
              ),
              if (onSendBeRealPrompt != null) ...[
                SizedBox(height: s.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => onSendBeRealPrompt!(),
                    icon: Icon(
                      Icons.flip_camera_android_rounded,
                      size: 16,
                      color: c.accentPrimary,
                    ),
                    label: const Text(AppCopy.beRealPromptCta),
                  ),
                ),
              ],

              // Scrollable Riwayat Locket (Locket History)
              if (locketHistory.isNotEmpty) ...[
                SizedBox(height: s.md),
                Text('Riwayat Locket', style: t.overline),
                SizedBox(height: s.xs),
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: locketHistory.length,
                    separatorBuilder: (_, __) => SizedBox(width: s.xs),
                    itemBuilder: (context, idx) {
                      final item = locketHistory[idx];
                      return GestureDetector(
                        onTap: () => PhotoLightbox.show(
                          context,
                          headers: mediaHeaders,
                          initialIndex: idx,
                          items: locketHistory
                              .map(
                                (h) => LightboxPhotoItem(
                                  url: resolveMediaUrl(h.url),
                                  secondaryUrl: h.secondaryUrl != null &&
                                          h.secondaryUrl!.isNotEmpty
                                      ? resolveMediaUrl(h.secondaryUrl!)
                                      : null,
                                  caption: h.caption,
                                  subtitle: h.createdAt > 0
                                      ? 'Locket · ${DateFormat('d MMM yyyy, HH:mm').format(DateTime.fromMillisecondsSinceEpoch(h.createdAt))}'
                                      : 'Riwayat Locket',
                                ),
                              )
                              .toList(),
                        ),
                        child: SizedBox(
                          width: 76,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: s.radiusSm,
                                child: SizedBox(
                                  width: 76,
                                  height: 68,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.network(
                                        resolveMediaUrl(
                                          item.thumbUrl ?? item.url,
                                        ),
                                        headers: mediaHeaders,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            ColoredBox(color: c.bgCanvas),
                                      ),
                                      if (item.secondaryUrl != null &&
                                          item.secondaryUrl!.isNotEmpty)
                                        Positioned(
                                          left: 4,
                                          top: 4,
                                          child: Container(
                                            width: 22,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: Border.all(
                                                color: Colors.white,
                                                width: 1.4,
                                              ),
                                            ),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(2.6),
                                              child: Image.network(
                                                resolveMediaUrl(
                                                  item.secondaryThumbUrl ??
                                                      item.secondaryUrl!,
                                                ),
                                                headers: mediaHeaders,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(height: s.xxs),
                              Text(
                                item.caption.isNotEmpty
                                    ? item.caption
                                    : DateFormat('d/M').format(
                                        DateTime.fromMillisecondsSinceEpoch(
                                          item.createdAt,
                                        ),
                                      ),
                                style: t.overline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: s.lg),

        // 2. Album Collections Header + Sortir + Simpan Momen
        Row(
          children: [
            Expanded(child: Text('Album Memori', style: t.displayMd)),
            OutlinedButton.icon(
              onPressed: () => _pickAndEditMoment(context),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Simpan Momen'),
            ),
          ],
        ),
        SizedBox(height: s.sm),

        // Album filter chips + Buat Album Baru + Sortir (Terbaru / Terlama)
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterPill(
                      label: 'Semua',
                      selected: selectedAlbumId == null,
                      onTap: () => onSelectAlbum(null),
                    ),
                    SizedBox(width: s.xs),
                    ...albums.map(
                      (album) => Padding(
                        padding: EdgeInsets.only(right: s.xs),
                        child: GestureDetector(
                          onLongPress: () => _confirmDeleteAlbum(context, album),
                          child: _FilterPill(
                            label: '${album.title} (${album.itemCount})',
                            selected: selectedAlbumId == album.id,
                            onTap: () => onSelectAlbum(album.id),
                          ),
                        ),
                      ),
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.add_rounded,
                        size: 16,
                        color: c.accentPrimary,
                      ),
                      label: const Text('Album Baru'),
                      onPressed: () => _openCreateAlbumDialog(context),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: s.xs),
            IconButton(
              tooltip: sortOrder == 'newest'
                  ? 'Urutkan: Terlama dulu'
                  : 'Urutkan: Terbaru dulu',
              onPressed: () =>
                  onChangeSort(sortOrder == 'newest' ? 'oldest' : 'newest'),
              icon: Icon(
                sortOrder == 'newest'
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 20,
              ),
            ),
          ],
        ),
        SizedBox(height: s.md),

        if (moments.isEmpty)
          CuteEmptyIllustration(
            kind: EmptyMascotKind.memories,
            message: AppCopy.emptyMemori,
            actionLabel: 'Simpan Momen Pertama',
            onAction: () => _pickAndEditMoment(context),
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
                  Row(
                    children: [
                      Expanded(child: Text(dateLabel, style: t.overline)),
                      if (albums.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => _openMoveToAlbumSheet(context, m),
                          icon: const Icon(
                            Icons.drive_file_move_outlined,
                            size: 16,
                          ),
                          label: const Text('Album'),
                        ),
                    ],
                  ),
                  SizedBox(height: s.xs),
                  if (m.media != null)
                    m.isBeReal && m.secondaryMedia != null
                        ? BeRealPhotoCard(
                            primaryUrl: resolveMediaUrl(m.media!.url),
                            secondaryUrl:
                                resolveMediaUrl(m.secondaryMedia!.url),
                            headers: mediaHeaders,
                            aspectRatio: 4 / 3,
                            borderRadius: 12,
                            onTapMain: () => _openMomentLightbox(context, m),
                          )
                        : GestureDetector(
                            onTap: () => _openMomentLightbox(context, m),
                            child: ClipRRect(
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

  Future<void> _openCreateAlbumDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Buat Album Baru', style: ctx.text.titleMd),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama album',
            hintText: 'mis. Liburan Bandung atau Date Night',
          ),
          onSubmitted: (_) => Navigator.of(ctx).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Buat'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await onCreateAlbum(ctrl.text.trim());
    }
    ctrl.dispose();
  }

  Future<void> _confirmDeleteAlbum(
    BuildContext context,
    MemoryAlbum album,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus album "${album.title}"?', style: ctx.text.titleMd),
        content: const Text(
          'Foto-foto di dalamnya tetap tersimpan aman di Memori.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus Album'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await onDeleteAlbum(album.id);
    }
  }

  Future<void> _openMoveToAlbumSheet(BuildContext context, Message msg) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.all(ctx.space.md),
              child: Text('Simpan ke Album', style: ctx.text.titleMd),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Tanpa album (Semua Memori)'),
              onTap: () {
                Navigator.of(ctx).pop();
                onMoveToAlbum(msg.id, null);
              },
            ),
            ...albums.map(
              (a) => ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(a.title),
                trailing: msg.albumId == a.id
                    ? Icon(Icons.check_rounded, color: ctx.colors.accentPrimary)
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  onMoveToAlbum(msg.id, a.id);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openMomentLightbox(BuildContext context, Message m) {
    final photoMoments = moments.where((x) => x.media != null).toList();
    final startIdx = photoMoments.indexWhere((x) => x.id == m.id);
    PhotoLightbox.show(
      context,
      headers: mediaHeaders,
      initialIndex: startIdx < 0 ? 0 : startIdx,
      items: photoMoments
          .map(
            (pm) => LightboxPhotoItem(
              url: resolveMediaUrl(pm.media!.url),
              secondaryUrl: pm.secondaryMedia != null
                  ? resolveMediaUrl(pm.secondaryMedia!.url)
                  : null,
              caption: pm.body,
              subtitle: pm.createdAt > 0
                  ? DateFormat('d MMM yyyy, HH:mm').format(
                      DateTime.fromMillisecondsSinceEpoch(pm.createdAt),
                    )
                  : '',
              actionLabel: albums.isNotEmpty ? 'Album' : null,
              onAction: albums.isNotEmpty
                  ? () => _openMoveToAlbumSheet(context, pm)
                  : null,
            ),
          )
          .toList(),
    );
  }

  Future<void> _pickAndEditMoment(BuildContext context) async {
    final bridge = beRealCamera;
    if (bridge != null && bridge.isSupported) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.flip_camera_android_rounded,
                  color: ctx.colors.accentPrimary,
                ),
                title: const Text(AppCopy.beRealCaptureCta),
                subtitle: const Text('Simpan momen 2 kamera ke Album Memori'),
                onTap: () => Navigator.of(ctx).pop('bereal'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Pilih Foto dari Galeri'),
                subtitle: const Text('Edit di Studio sebelum disimpan'),
                onTap: () => Navigator.of(ctx).pop('gallery'),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !context.mounted) return;
      if (choice == 'bereal') {
        final res = await launchBeRealCaptureFlow(
          context,
          cameraBridge: bridge,
          mode: PhotoEditorMode.chat,
          submitLabel: 'Simpan Memori',
          captionHint: 'Tulis sedikit kenangan biar ingat terus...',
        );
        if (res == null) return;
        await onAddMoment(
          res.primaryFile,
          res.caption,
          secondaryFile: res.secondaryFile,
          albumId: selectedAlbumId,
        );
        return;
      }
    }

    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      imageQuality: 90,
    );
    if (picked == null || !context.mounted) return;

    final edited = await Navigator.of(context).push<PhotoEditorResult>(
      MaterialPageRoute<PhotoEditorResult>(
        builder: (_) => PhotoEditorScreen(
          imageFile: File(picked.path),
          mode: PhotoEditorMode.chat,
          captionHint: 'Tulis sedikit kenangan biar ingat terus...',
        ),
      ),
    );
    if (edited == null) return;
    await onAddMoment(edited.file, edited.caption, albumId: selectedAlbumId);
  }
}

/// Shared Date Ideas / Next Meetup Checklist + interactive Date Roulette.
class ChecklistView extends StatefulWidget {
  const ChecklistView({
    super.key,
    required this.items,
    required this.onAdd,
    required this.onToggle,
    required this.onDelete,
    this.watchlist = const <WatchlistItem>[],
    this.onSendToChat,
  });

  final List<ChecklistItem> items;
  final Future<void> Function(String title) onAdd;
  final Future<void> Function(int id, bool isDone) onToggle;
  final Future<void> Function(int id) onDelete;
  final List<WatchlistItem> watchlist;
  final ValueChanged<String>? onSendToChat;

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
        if (widget.onSendToChat != null)
          DateRouletteCard(
            checklist: widget.items,
            watchlist: widget.watchlist,
            onSendToChat: widget.onSendToChat!,
          ),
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
