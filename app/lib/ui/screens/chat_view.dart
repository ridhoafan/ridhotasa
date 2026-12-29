import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/kopi_mochi_stickers.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/create_channel_dialog.dart';
import '../widgets/photo_editor_screen.dart';

/// Airy, editorial chat view for `# obrolan` and custom chat spaces.
/// Features:
/// - Camera + Gallery directly beside composer -> WhatsApp-style [PhotoEditorScreen]
/// - 12 local Kopi & Mochi Stickers tray
/// - Zoomable photo viewer + 1-tap "Simpan ke Album Memori"
/// - Discord-style Live Call Card (`[CALL_ACTIVE:...]`) & Call Log (`[CALL_ENDED:...]`, `[CALL_MISSED:...]`)
class ChatView extends StatefulWidget {
  const ChatView({
    super.key,
    required this.channel,
    required this.selfUser,
    required this.partnerUser,
    required this.messages,
    required this.partnerTyping,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onSendText,
    required this.onSendPhoto,
    required this.onToggleReaction,
    required this.onTogglePin,
    required this.onDeleteMessage,
    required this.onTypingChanged,
    this.onOpenLocket,
    this.onJoinCallFromCard,
    this.onSaveMediaToMemories,
    this.compact = false,
  });

  final Channel channel;
  final UserProfile selfUser;
  final UserProfile partnerUser;
  final List<Message> messages;
  final bool partnerTyping;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final Future<void> Function(String body, {int? replyToId}) onSendText;
  final Future<void> Function(File file, {String caption}) onSendPhoto;
  final Future<void> Function(int messageId, String emoji) onToggleReaction;
  final Future<void> Function(int messageId) onTogglePin;
  final Future<void> Function(int messageId) onDeleteMessage;
  final ValueChanged<bool> onTypingChanged;
  final VoidCallback? onOpenLocket;
  final VoidCallback? onJoinCallFromCard;
  final Future<void> Function(Message message)? onSaveMediaToMemories;
  final bool compact;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  Message? _replyingTo;
  bool _sending = false;
  bool _isTyping = false;
  bool _showStickerTray = false;

  @override
  void dispose() {
    _composer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _composer.text.trim();
    if (body.isEmpty || _sending) return;
    HapticFeedback.lightImpact();
    final replyId = _replyingTo?.id;
    _composer.clear();
    setState(() {
      _sending = true;
      _replyingTo = null;
    });
    _setTyping(false);
    try {
      await widget.onSendText(body, replyToId: replyId);
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendSticker(KopiMochiStickerSpec spec) async {
    if (_sending) return;
    HapticFeedback.lightImpact();
    setState(() {
      _sending = true;
      _showStickerTray = false;
    });
    try {
      await widget.onSendText(encodeStickerBody(spec.id));
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickEditAndSendPhoto(ImageSource source) async {
    if (_sending) return;
    HapticFeedback.selectionClick();
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1920,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;

      final edited = await Navigator.of(context).push<PhotoEditorResult>(
        MaterialPageRoute<PhotoEditorResult>(
          builder: (_) => PhotoEditorScreen(
            imageFile: File(picked.path),
            mode: PhotoEditorMode.chat,
            captionHint: 'Tulis pesan untuk foto ini...',
          ),
        ),
      );
      if (edited == null || !mounted) return;

      setState(() => _sending = true);
      await widget.onSendPhoto(edited.file, caption: edited.caption);
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _setTyping(bool next) {
    if (_isTyping == next) return;
    _isTyping = next;
    widget.onTypingChanged(next);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final isMobile = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    final pinnedMessages = widget.messages
        .where((m) => m.isPinned)
        .toList(growable: false);

    return Column(
      children: [
        if (!widget.compact)
          Container(
            height: 54,
            padding: EdgeInsets.symmetric(horizontal: s.md),
            decoration: BoxDecoration(
              color: c.bgCanvas,
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: Row(
              children: [
                Icon(
                  iconDataForChannel(widget.channel.icon, widget.channel.kind),
                  size: 18,
                  color: c.accentPrimary,
                ),
                SizedBox(width: s.xs),
                Expanded(
                  child: Text(
                    '# ${widget.channel.name}',
                    style: t.titleSm,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onOpenLocket != null)
                  OutlinedButton.icon(
                    onPressed: widget.onOpenLocket,
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: const Text('Jepret Locket'),
                  ),
              ],
            ),
          ),

        // Compact pinned bar
        if (pinnedMessages.isNotEmpty)
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
            decoration: BoxDecoration(
              color: c.accentSoft.withValues(alpha: 0.55),
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: Row(
              children: [
                Icon(Icons.push_pin_rounded, size: 15, color: c.accentPrimary),
                SizedBox(width: s.xs),
                Expanded(
                  child: Text(
                    pinnedMessages.last.body.isNotEmpty
                        ? pinnedMessages.last.body
                        : 'Foto tersemat',
                    style: t.bodySm.copyWith(color: c.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

        // Message stream directly on bgCanvas (zero nested cards)
        Expanded(
          child: widget.messages.isEmpty
              ? const CuteEmptyIllustration(
                  kind: EmptyMascotKind.chat,
                  message: AppCopy.emptyChat,
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: s.chatMaxWidth),
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.symmetric(
                        horizontal: s.md,
                        vertical: s.md,
                      ),
                      itemCount: widget.messages.length,
                      itemBuilder: (context, index) {
                        final msg = widget.messages[index];

                        // Discord-style Live Call Card & Call Log system rows
                        if (msg.kind == 'system' &&
                            msg.body.startsWith('[CALL_')) {
                          return _CallLogSystemRow(
                            message: msg,
                            onJoinCall: widget.onJoinCallFromCard,
                          );
                        }

                        final prev = index > 0 ? widget.messages[index - 1] : null;
                        final isGrouped = prev != null &&
                            prev.kind != 'system' &&
                            prev.senderId == msg.senderId &&
                            (msg.createdAt - prev.createdAt).abs() < 300000 &&
                            msg.replyToId == null;
                        final isSelf = msg.senderId == widget.selfUser.id;
                        final sender =
                            isSelf ? widget.selfUser : widget.partnerUser;
                        Message? replied;
                        if (msg.replyToId != null) {
                          for (final m in widget.messages) {
                            if (m.id == msg.replyToId) {
                              replied = m;
                              break;
                            }
                          }
                        }

                        return _MessageRow(
                          message: msg,
                          sender: sender,
                          isSelf: isSelf,
                          isGrouped: isGrouped,
                          repliedMessage: replied,
                          resolveMediaUrl: widget.resolveMediaUrl,
                          mediaHeaders: widget.mediaHeaders,
                          onReply: () => setState(() => _replyingTo = msg),
                          onToggleReaction: (emoji) {
                            HapticFeedback.selectionClick();
                            widget.onToggleReaction(msg.id, emoji);
                          },
                          onTogglePin: () => widget.onTogglePin(msg.id),
                          onDelete: isSelf
                              ? () => widget.onDeleteMessage(msg.id)
                              : null,
                          onSaveToMemories: msg.media != null &&
                                  widget.onSaveMediaToMemories != null
                              ? () => widget.onSaveMediaToMemories!(msg)
                              : null,
                        );
                      },
                    ),
                  ),
                ),
        ),

        // Partner typing indicator
        if (widget.partnerTyping)
          Padding(
            padding: EdgeInsets.fromLTRB(s.md, 0, s.md, s.xxs),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${widget.partnerUser.displayName} lagi ngetik...',
                style: t.bodySm.copyWith(
                  fontStyle: FontStyle.italic,
                  color: c.accentPartner,
                ),
              ),
            ),
          ),

        // Reply bar
        if (_replyingTo != null)
          Container(
            padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
            decoration: BoxDecoration(
              color: c.bgRail,
              border: Border(top: BorderSide(color: c.borderHairline)),
            ),
            child: Row(
              children: [
                Icon(Icons.reply_rounded, size: 16, color: c.accentPrimary),
                SizedBox(width: s.xs),
                Expanded(
                  child: Text(
                    'Membalas: ${_replyingTo!.body}',
                    style: t.bodySm,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Batal balas',
                  onPressed: () => setState(() => _replyingTo = null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),

        // 12-Sticker Kopi & Mochi Tray
        if (_showStickerTray)
          KopiMochiStickerTray(onSelectSticker: _sendSticker),

        // Composer bar (Camera + Gallery + Stickers + Input + Send)
        Container(
          padding: EdgeInsets.fromLTRB(s.xs, s.xs, s.sm, s.sm),
          decoration: BoxDecoration(
            color: c.bgCanvas,
            border: Border(top: BorderSide(color: c.borderHairline)),
          ),
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: s.chatMaxWidth),
                child: Row(
                  children: [
                    if (isMobile)
                      IconButton(
                        tooltip: 'Ambil foto kamera',
                        onPressed: _sending
                            ? null
                            : () => _pickEditAndSendPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined),
                      ),
                    IconButton(
                      tooltip: 'Pilih foto galeri',
                      onPressed: _sending
                          ? null
                          : () => _pickEditAndSendPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_outlined),
                    ),
                    IconButton(
                      tooltip: 'Stiker Kopi & Mochi',
                      onPressed: () => setState(
                        () => _showStickerTray = !_showStickerTray,
                      ),
                      icon: Icon(
                        _showStickerTray
                            ? Icons.keyboard_rounded
                            : Icons.sentiment_satisfied_alt_outlined,
                        color: _showStickerTray
                            ? c.accentPrimary
                            : c.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _composer,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onTap: () {
                          if (_showStickerTray) {
                            setState(() => _showStickerTray = false);
                          }
                        },
                        onChanged: (val) => _setTyping(val.trim().isNotEmpty),
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Tulis di #${widget.channel.name}...',
                        ),
                      ),
                    ),
                    SizedBox(width: s.xs),
                    Semantics(
                      button: true,
                      label: 'Kirim pesan',
                      child: FilledButton(
                        onPressed: _sending ? null : _send,
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.all(s.sm),
                          minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
                        ),
                        child: const Icon(Icons.send_rounded, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Discord-style Live Call Card (`[CALL_ACTIVE:<epoch>:<caller>]`) and Call Log
/// (`[CALL_ENDED:<sec>]` / `[CALL_MISSED:<caller>]`) inside `# obrolan`.
class _CallLogSystemRow extends StatelessWidget {
  const _CallLogSystemRow({
    required this.message,
    this.onJoinCall,
  });

  final Message message;
  final VoidCallback? onJoinCall;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final body = message.body.trim();
    final timeStr = message.createdAt > 0
        ? DateFormat('HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch(message.createdAt),
          )
        : '';

    final isActive = body.startsWith('[CALL_ACTIVE:');
    final isMissed = body.startsWith('[CALL_MISSED:');

    String headline = 'Panggilan suara selesai';
    String subtitle = timeStr;
    IconData icon = Icons.call_rounded;
    Color accent = c.statusOnline;

    if (isActive && body.endsWith(']')) {
      final parts = body.substring(13, body.length - 1).split(':');
      final caller = parts.length >= 2 ? parts.sublist(1).join(':') : 'Pasangan';
      headline = '$caller memulai Ruang Berdua';
      subtitle = 'Sedang berlangsung sekarang';
      icon = Icons.headphones_rounded;
      accent = c.statusOnline;
    } else if (body.startsWith('[CALL_ENDED:') && body.endsWith(']')) {
      final secs = int.tryParse(body.substring(12, body.length - 1)) ?? 0;
      final mins = secs ~/ 60;
      final rem = secs % 60;
      final dur = mins > 0 ? '${mins}m ${rem}d' : '${rem}d';
      headline = 'Panggilan selesai ($dur)';
      subtitle = timeStr;
      icon = Icons.call_end_rounded;
      accent = c.textSecondary;
    } else if (isMissed && body.endsWith(']')) {
      final caller = body.substring(13, body.length - 1);
      headline = 'Panggilan tak terjawab dari $caller';
      subtitle = timeStr;
      icon = Icons.call_missed_rounded;
      accent = c.accentPartner;
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: s.xs),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.sm),
        decoration: BoxDecoration(
          color: isActive ? c.accentSoft.withValues(alpha: 0.65) : c.bgSurface,
          borderRadius: s.radiusMd,
          border: Border.all(
            color: isActive
                ? c.statusOnline.withValues(alpha: 0.5)
                : c.borderHairline,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 20),
            SizedBox(width: s.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(headline, style: t.labelMd),
                  if (subtitle.isNotEmpty)
                    Text(subtitle, style: t.bodySm.copyWith(fontSize: 12)),
                ],
              ),
            ),
            if (isActive && onJoinCall != null) ...[
              SizedBox(width: s.xs),
              FilledButton(
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  onJoinCall!();
                },
                child: const Text('Gabung Ruang'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.sender,
    required this.isSelf,
    required this.isGrouped,
    required this.repliedMessage,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onReply,
    required this.onToggleReaction,
    required this.onTogglePin,
    this.onDelete,
    this.onSaveToMemories,
  });

  final Message message;
  final UserProfile sender;
  final bool isSelf;
  final bool isGrouped;
  final Message? repliedMessage;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final VoidCallback onReply;
  final ValueChanged<String> onToggleReaction;
  final VoidCallback onTogglePin;
  final VoidCallback? onDelete;
  final Future<void> Function()? onSaveToMemories;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final timeStr = message.createdAt > 0
        ? DateFormat('HH:mm').format(
            DateTime.fromMillisecondsSinceEpoch(message.createdAt),
          )
        : '';
    final stickerId = parseStickerId(message.body);
    final sticker = stickerId != null ? stickerById(stickerId) : null;

    return InkWell(
      borderRadius: s.radiusSm,
      onLongPress: () => _showMessageActions(context),
      child: Padding(
        padding: EdgeInsets.only(
          top: isGrouped ? s.xxs : s.sm,
          bottom: s.xxs,
          left: s.xs,
          right: s.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isGrouped)
              _SenderAvatar(
                user: sender,
                resolveMediaUrl: resolveMediaUrl,
                mediaHeaders: mediaHeaders,
              )
            else
              const SizedBox(width: 36),
            SizedBox(width: s.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isGrouped)
                    Row(
                      children: [
                        Text(
                          sender.displayName,
                          style: t.labelMd.copyWith(
                            color: isSelf ? c.accentPrimary : c.accentPartner,
                          ),
                        ),
                        SizedBox(width: s.xs),
                        Text(timeStr, style: t.monoSm),
                        if (message.isPinned) ...[
                          SizedBox(width: s.xs),
                          Icon(
                            Icons.push_pin_rounded,
                            size: 13,
                            color: c.accentPrimary,
                          ),
                        ],
                      ],
                    ),
                  if (repliedMessage != null)
                    Container(
                      margin: EdgeInsets.only(top: s.xxs, bottom: s.xxs),
                      padding: EdgeInsets.symmetric(
                        horizontal: s.xs,
                        vertical: s.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: s.radiusSm,
                        border: Border(
                          left: BorderSide(color: c.accentPrimary, width: 2.5),
                        ),
                      ),
                      child: Text(
                        repliedMessage!.body,
                        style: t.bodySm,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (sticker != null)
                    Padding(
                      padding: EdgeInsets.only(top: s.xs),
                      child: KopiMochiStickerWidget(spec: sticker, size: 124),
                    )
                  else if (message.body.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: isGrouped ? 0 : 2),
                      child: SelectableText(message.body, style: t.bodyMd),
                    ),
                  if (message.media != null) ...[
                    SizedBox(height: s.xs),
                    GestureDetector(
                      onTap: () => _openPhotoPreview(context),
                      child: ClipRRect(
                        borderRadius: s.radiusMd,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 320,
                            maxHeight: 260,
                          ),
                          child: Image.network(
                            resolveMediaUrl(
                              message.media!.thumbUrl ?? message.media!.url,
                            ),
                            headers: mediaHeaders,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              padding: EdgeInsets.all(s.sm),
                              color: c.bgSurface,
                              child: Text(
                                message.media!.originalName,
                                style: t.bodySm,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (message.reactions.isNotEmpty) ...[
                    SizedBox(height: s.xs),
                    Wrap(
                      spacing: s.xs,
                      runSpacing: s.xxs,
                      children: message.reactions.map((r) {
                        return InkWell(
                          borderRadius: s.radiusPill,
                          onTap: () => onToggleReaction(r.emoji),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s.xs,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: c.bgSurface,
                              borderRadius: s.radiusPill,
                              border: Border.all(color: c.borderHairline),
                            ),
                            child: Text(
                              '${r.emoji} ${r.userIds.length}',
                              style: t.labelSm,
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPhotoPreview(BuildContext context) async {
    final media = message.media;
    if (media == null) return;
    final c = context.colors;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          backgroundColor: c.bgCanvas,
          appBar: AppBar(
            backgroundColor: c.bgRail,
            title: Text(
              message.body.isNotEmpty ? message.body : media.originalName,
              style: ctx.text.titleSm,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (onSaveToMemories != null)
                TextButton.icon(
                  onPressed: () async {
                    await onSaveToMemories!();
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                  },
                  icon: const Icon(Icons.photo_album_outlined, size: 18),
                  label: const Text('Simpan ke Memori'),
                ),
            ],
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Image.network(
                resolveMediaUrl(media.url),
                headers: mediaHeaders,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMessageActions(BuildContext context) async {
    final s = context.space;
    final t = context.text;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.all(s.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: s.xs,
                  children: AppCopy.quickReactions.map((emoji) {
                    return ActionChip(
                      label: Text(emoji, style: const TextStyle(fontSize: 18)),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onToggleReaction(emoji);
                      },
                    );
                  }).toList(growable: false),
                ),
                SizedBox(height: s.sm),
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: Text('Balas pesan', style: t.bodyMd),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onReply();
                  },
                ),
                if (onSaveToMemories != null)
                  ListTile(
                    leading: const Icon(Icons.photo_album_outlined),
                    title: Text('Simpan ke Album Memori', style: t.bodyMd),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      onSaveToMemories!();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.push_pin_outlined),
                  title: Text(
                    message.isPinned ? 'Lepas sematan' : 'Sematkan pesan',
                    style: t.bodyMd,
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onTogglePin();
                  },
                ),
                if (onDelete != null)
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: context.colors.statusDanger,
                    ),
                    title: Text(
                      'Hapus pesan',
                      style: t.bodyMd.copyWith(
                        color: context.colors.statusDanger,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      onDelete!();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SenderAvatar extends StatelessWidget {
  const _SenderAvatar({
    required this.user,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
  });

  final UserProfile user;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = user.avatarUrl;
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          resolveMediaUrl(avatarUrl),
          headers: mediaHeaders,
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => MascotAvatarBadge(
            character: mascotForUserSlot(user.id),
            showPresenceDot: false,
            size: 36,
          ),
        ),
      );
    }
    return MascotAvatarBadge(
      character: mascotForUserSlot(user.id),
      showPresenceDot: false,
      size: 36,
    );
  }
}
