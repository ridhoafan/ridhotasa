import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/create_channel_dialog.dart';

/// Airy, editorial chat view for `# obrolan` and any custom chat space.
/// Zero nested cards: messages flow directly on `bgCanvas` with compact
/// consecutive grouping, inline reactions, pinning, replies, and photo uploads.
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

  @override
  void dispose() {
    _composer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _composer.text.trim();
    if (body.isEmpty || _sending) return;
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

  Future<void> _pickAndSendPhoto() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        imageQuality: 88,
      );
      if (picked == null) return;
      setState(() => _sending = true);
      await widget.onSendPhoto(File(picked.path));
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
                    label: const Text('Locket'),
                  ),
              ],
            ),
          ),

        // Compact pinned bar (if any pinned message exists)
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

        // Message stream (directly on bgCanvas, max comfortable reading measure)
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
                        final prev = index > 0 ? widget.messages[index - 1] : null;
                        final isGrouped = prev != null &&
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
                          onToggleReaction: (emoji) =>
                              widget.onToggleReaction(msg.id, emoji),
                          onTogglePin: () => widget.onTogglePin(msg.id),
                          onDelete: isSelf
                              ? () => widget.onDeleteMessage(msg.id)
                              : null,
                        );
                      },
                    ),
                  ),
                ),
        ),

        // Partner typing line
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

        // Reply banner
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

        // Warm Composer bar
        Container(
          padding: EdgeInsets.fromLTRB(s.sm, s.xs, s.sm, s.sm),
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
                    IconButton(
                      tooltip: 'Kirim foto',
                      onPressed: _sending ? null : _pickAndSendPhoto,
                      icon: const Icon(Icons.photo_outlined),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _composer,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onChanged: (val) => _setTyping(val.trim().isNotEmpty),
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Tulis sesuatu di #${widget.channel.name}...',
                          border: OutlineInputBorder(
                            borderRadius: s.radiusPill,
                            borderSide: BorderSide(color: c.borderHairline),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: s.radiusPill,
                            borderSide: BorderSide(color: c.borderHairline),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: s.radiusPill,
                            borderSide: BorderSide(
                              color: c.accentPrimary,
                              width: 1.5,
                            ),
                          ),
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
              MascotAvatarBadge(
                character: mascotForUserSlot(sender.id),
                showPresenceDot: false,
                size: 36,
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
                  if (message.body.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: isGrouped ? 0 : 2),
                      child: SelectableText(message.body, style: t.bodyMd),
                    ),
                  if (message.media != null) ...[
                    SizedBox(height: s.xs),
                    ClipRRect(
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
