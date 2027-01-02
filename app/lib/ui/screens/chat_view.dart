import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../core/network/session_store.dart';
import '../../platform/bereal_camera_bridge.dart';
import '../../platform/voice_note_recorder.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/kopi_mochi_stickers.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/bereal_photo_card.dart';
import '../widgets/bereal_preview_screen.dart';
import '../widgets/chat_wallpaper_layer.dart';
import '../widgets/create_channel_dialog.dart';
import '../widgets/photo_editor_screen.dart';
import '../widgets/photo_lightbox.dart';
import '../widgets/voice_note_bubble.dart';

/// **WhatsApp × Discord** hybrid Chat View for `# obrolan` and custom chat spaces:
/// - Chat Wallpaper backdrop (solid / Kopi & Mochi doodles / stars / hearts / photo + dim)
/// - Dual message style: **Bubble WA** (right/left bubbles, asymmetric tails, `✓`/`✓✓` read ticks,
///   date divider pills) OR **Discord Kompak** (full-width editorial stream)
/// - Swipe-Right-to-Reply + Double-Tap Heart + Edit (`(diedit)`) + Copy
/// - Unified WhatsApp Floating Pill Composer with dynamic **Send / Voice Note Mic** button,
///   live amplitude waveform recording bar, Camera, Gallery -> Interactive Crop Photo Editor,
///   and 12 handcrafted Kopi & Mochi Stickers!
/// - In-Chat Search bar + Shared Media Gallery sheet!
class ChatView extends StatefulWidget {
  const ChatView({
    super.key,
    required this.channel,
    required this.selfUser,
    required this.partnerUser,
    required this.messages,
    required this.partnerTyping,
    required this.partnerLastReadId,
    required this.appearance,
    required this.voiceRecorder,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onSendText,
    required this.onEditText,
    required this.onSendPhoto,
    required this.onSendVoiceNote,
    required this.onToggleReaction,
    required this.onTogglePin,
    required this.onDeleteMessage,
    required this.onTypingChanged,
    required this.onSearchMessages,
    required this.onLoadChannelMedia,
    this.onOpenLocket,
    this.onJoinCallFromCard,
    this.onSaveMediaToMemories,
    this.beRealCamera,
    this.searchTrigger,
    this.mediaGalleryTrigger,
    this.compact = false,
  });

  final Channel channel;
  final UserProfile selfUser;
  final UserProfile partnerUser;
  final List<Message> messages;
  final bool partnerTyping;
  final int partnerLastReadId;
  final AppearancePreferences appearance;
  final VoiceNoteRecorder voiceRecorder;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final Future<void> Function(String body, {int? replyToId}) onSendText;
  final Future<void> Function(int messageId, String body) onEditText;
  final Future<void> Function(
    File file, {
    File? secondaryFile,
    String caption,
  }) onSendPhoto;
  final Future<void> Function(VoiceNoteRecording recording, {int? replyToId})
      onSendVoiceNote;
  final Future<void> Function(int messageId, String emoji) onToggleReaction;
  final Future<void> Function(int messageId) onTogglePin;
  final Future<void> Function(int messageId) onDeleteMessage;
  final ValueChanged<bool> onTypingChanged;
  final Future<List<Message>> Function(String query) onSearchMessages;
  final Future<List<Message>> Function() onLoadChannelMedia;
  final VoidCallback? onOpenLocket;
  final VoidCallback? onJoinCallFromCard;
  final Future<void> Function(Message message)? onSaveMediaToMemories;
  final BeRealCameraBridge? beRealCamera;
  final ValueListenable<int>? searchTrigger;
  final ValueListenable<int>? mediaGalleryTrigger;
  final bool compact;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final TextEditingController _composer = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();

  Message? _replyingTo;
  Message? _editingMessage;
  bool _sending = false;
  bool _isTyping = false;
  bool _showStickerTray = false;
  bool _searchOpen = false;
  bool _showScrollToBottom = false;
  int _unreadBelowCount = 0;
  List<Message>? _searchResults;

  StreamSubscription<double>? _ampSub;
  final List<double> _liveAmps = <double>[];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
    widget.searchTrigger?.addListener(_onExternalSearchTrigger);
    widget.mediaGalleryTrigger?.addListener(_onExternalMediaTrigger);
    _ampSub = widget.voiceRecorder.amplitudeStream.listen((amp) {
      if (!mounted) return;
      setState(() {
        _liveAmps.add(amp);
        if (_liveAmps.length > 22) _liveAmps.removeAt(0);
      });
    });
  }

  @override
  void didUpdateWidget(covariant ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchTrigger != widget.searchTrigger) {
      oldWidget.searchTrigger?.removeListener(_onExternalSearchTrigger);
      widget.searchTrigger?.addListener(_onExternalSearchTrigger);
    }
    if (oldWidget.mediaGalleryTrigger != widget.mediaGalleryTrigger) {
      oldWidget.mediaGalleryTrigger?.removeListener(_onExternalMediaTrigger);
      widget.mediaGalleryTrigger?.addListener(_onExternalMediaTrigger);
    }
    if (oldWidget.channel.id != widget.channel.id) {
      _replyingTo = null;
      _editingMessage = null;
      _searchOpen = false;
      _searchResults = null;
      _searchCtrl.clear();
      _showScrollToBottom = false;
      _unreadBelowCount = 0;
      _scrollToBottom(jump: true);
    } else if (widget.messages.length > oldWidget.messages.length) {
      final delta = widget.messages.length - oldWidget.messages.length;
      if (_showScrollToBottom) {
        _unreadBelowCount += delta;
      } else {
        _scrollToBottom();
      }
    }
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final awayFromBottom = _scrollController.offset > 180;
    if (awayFromBottom != _showScrollToBottom) {
      setState(() {
        _showScrollToBottom = awayFromBottom;
        if (!awayFromBottom) {
          _unreadBelowCount = 0;
        }
      });
    }
  }

  void _onExternalSearchTrigger() {
    if (!mounted) return;
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _searchCtrl.clear();
        _searchResults = null;
      }
    });
  }

  void _onExternalMediaTrigger() {
    if (!mounted) return;
    unawaited(_openMediaGallery());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    widget.searchTrigger?.removeListener(_onExternalSearchTrigger);
    widget.mediaGalleryTrigger?.removeListener(_onExternalMediaTrigger);
    _ampSub?.cancel();
    _composer.dispose();
    _searchCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _composer.text.trim();
    if (body.isEmpty || _sending) return;
    HapticFeedback.lightImpact();

    final editing = _editingMessage;
    final replyId = _replyingTo?.id;
    _composer.clear();
    setState(() {
      _sending = true;
      _replyingTo = null;
      _editingMessage = null;
    });
    _setTyping(false);
    try {
      if (editing != null) {
        await widget.onEditText(editing.id, body);
      } else {
        await widget.onSendText(body, replyToId: replyId);
        _scrollToBottom();
      }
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

  Future<void> _startVoiceRecording() async {
    HapticFeedback.mediumImpact();
    _liveAmps.clear();
    final started = await widget.voiceRecorder.startRecording();
    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Izinkan mikrofon dulu ya untuk merekam pesan suara.'),
        ),
      );
    }
  }

  Future<void> _finishVoiceRecording() async {
    final rec = await widget.voiceRecorder.stopRecording();
    if (rec == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rekaman terlalu singkat.')),
        );
      }
      return;
    }
    HapticFeedback.mediumImpact();
    final replyId = _replyingTo?.id;
    setState(() {
      _sending = true;
      _replyingTo = null;
    });
    try {
      await widget.onSendVoiceNote(rec, replyToId: replyId);
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _cancelVoiceRecording() async {
    HapticFeedback.lightImpact();
    await widget.voiceRecorder.cancelRecording();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppCopy.voiceNoteCanceled)),
      );
    }
  }

  Future<void> _runSearch(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _searchResults = null);
      return;
    }
    final res = await widget.onSearchMessages(q.trim());
    if (mounted) setState(() => _searchResults = res);
  }

  Future<void> _openMediaGallery() async {
    final items = await widget.onLoadChannelMedia();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final s = ctx.space;
        final t = ctx.text;
        final photos = items.where((m) => m.media != null).toList(growable: false);
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(s.md, s.sm, s.xs, s.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Galeri Media #${widget.channel.name}',
                        style: t.titleSm,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup galeri',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: photos.isEmpty
                    ? const CuteEmptyIllustration(
                        kind: EmptyMascotKind.memories,
                        message: AppCopy.emptyMediaGallery,
                      )
                    : GridView.builder(
                        padding: EdgeInsets.all(s.sm),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemCount: photos.length,
                        itemBuilder: (_, idx) {
                          final m = photos[idx];
                          final media = m.media!;
                          return ClipRRect(
                            borderRadius: s.radiusSm,
                            child: m.kind == 'voice'
                                ? ColoredBox(
                                    color: ctx.colors.bgSurface,
                                    child: Center(
                                      child: Icon(
                                        Icons.mic_rounded,
                                        color: ctx.colors.accentPrimary,
                                      ),
                                    ),
                                  )
                                : Image.network(
                                    widget.resolveMediaUrl(
                                      media.thumbUrl ?? media.url,
                                    ),
                                    headers: widget.mediaHeaders,
                                    fit: BoxFit.cover,
                                  ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _setTyping(bool next) {
    if (_isTyping == next) return;
    _isTyping = next;
    widget.onTypingChanged(next);
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (jump) {
        _scrollController.jumpTo(0);
      } else {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
      if (mounted && (_showScrollToBottom || _unreadBelowCount > 0)) {
        setState(() {
          _showScrollToBottom = false;
          _unreadBelowCount = 0;
        });
      }
    });
  }

  static String _dateDividerLabel(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Hari ini';
    if (diff == 1) return 'Kemarin';
    return DateFormat('d MMM yyyy').format(dt);
  }

  static bool _isSameDay(int aMs, int bMs) {
    final a = DateTime.fromMillisecondsSinceEpoch(aMs);
    final b = DateTime.fromMillisecondsSinceEpoch(bMs);
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final isMobile = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final displayMessages = _searchResults ?? widget.messages;
    final useWaBubbles = widget.appearance.isWhatsAppStyle;

    final pinnedMessages = widget.messages
        .where((m) => m.isPinned)
        .toList(growable: false);

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Custom Chat Wallpaper Layer (RepaintBoundary isolated)
        ChatWallpaperLayer(
          mode: widget.appearance.wallpaperMode,
          photoPath: widget.appearance.wallpaperPhotoPath,
          dimOpacity: widget.appearance.wallpaperDim,
        ),

        // 2. Chat Stream + Header + Unified Composer
        Column(
          children: [
            // Desktop Channel Header (hidden on Mobile compact to kill triple top bar!)
            if (!widget.compact)
              Container(
                height: 54,
                padding: EdgeInsets.symmetric(horizontal: s.md),
                decoration: BoxDecoration(
                  color: c.bgRail.withValues(alpha: 0.94),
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
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '# ${widget.channel.name}',
                            style: t.titleSm,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.channel.topic.isNotEmpty)
                            Text(
                              widget.channel.topic,
                              style: t.overline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cari pesan',
                      onPressed: () => setState(() {
                        _searchOpen = !_searchOpen;
                        if (!_searchOpen) {
                          _searchCtrl.clear();
                          _searchResults = null;
                        }
                      }),
                      icon: Icon(
                        _searchOpen ? Icons.close_rounded : Icons.search_rounded,
                        size: 20,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Galeri Media',
                      onPressed: _openMediaGallery,
                      icon: const Icon(Icons.perm_media_outlined, size: 20),
                    ),
                    if (widget.onOpenLocket != null) ...[
                      SizedBox(width: s.xs),
                      OutlinedButton.icon(
                        onPressed: widget.onOpenLocket,
                        icon: const Icon(Icons.photo_camera_outlined, size: 16),
                        label: const Text('Locket'),
                      ),
                    ],
                  ],
                ),
              ),

            // Mobile quick Search / Media bar only when explicitly toggled
            if (_searchOpen)
              Container(
                padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
                decoration: BoxDecoration(
                  color: c.bgRail,
                  border: Border(bottom: BorderSide(color: c.borderHairline)),
                ),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  onChanged: _runSearch,
                  decoration: InputDecoration(
                    hintText: AppCopy.searchPlaceholder(widget.channel.name),
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: IconButton(
                      tooltip: 'Tutup pencarian',
                      onPressed: () => setState(() {
                        _searchOpen = false;
                        _searchCtrl.clear();
                        _searchResults = null;
                      }),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ),
              ),

            // Compact pinned bar + subtle quick Search/Media buttons when compact
            if (pinnedMessages.isNotEmpty)
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
                decoration: BoxDecoration(
                  color: c.bgRail.withValues(alpha: 0.92),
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
                    if (widget.compact) ...[
                      IconButton(
                        tooltip: 'Cari pesan',
                        onPressed: () => setState(() {
                          _searchOpen = !_searchOpen;
                          if (!_searchOpen) {
                            _searchCtrl.clear();
                            _searchResults = null;
                          }
                        }),
                        icon: const Icon(Icons.search_rounded, size: 18),
                      ),
                      IconButton(
                        tooltip: 'Galeri media',
                        onPressed: _openMediaGallery,
                        icon: const Icon(Icons.perm_media_outlined, size: 18),
                      ),
                    ],
                  ],
                ),
              ),

            // Message Stream (WhatsApp Bubbles OR Discord Compact — bottom-anchored!)
            Expanded(
              child: displayMessages.isEmpty
                  ? CuteEmptyIllustration(
                      kind: EmptyMascotKind.chat,
                      message: _searchResults != null
                          ? 'Tidak ada pesan yang cocok dengan pencarianmu.'
                          : AppCopy.emptyChat,
                    )
                  : Stack(
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: s.chatMaxWidth),
                            child: ListView.builder(
                              controller: _scrollController,
                              reverse: true,
                              padding: EdgeInsets.symmetric(
                                horizontal: s.sm,
                                vertical: s.md,
                              ),
                              itemCount: displayMessages.length,
                              itemBuilder: (context, revIndex) {
                                final index = displayMessages.length - 1 - revIndex;
                                final msg = displayMessages[index];
                                final prev =
                                    index > 0 ? displayMessages[index - 1] : null;
                            final showDatePill = msg.createdAt > 0 &&
                                (prev == null ||
                                    prev.createdAt <= 0 ||
                                    !_isSameDay(prev.createdAt, msg.createdAt));

                            Widget rowWidget;
                            if (msg.kind == 'system' &&
                                msg.body.startsWith('[CALL_')) {
                              rowWidget = _CallLogSystemRow(
                                message: msg,
                                onJoinCall: widget.onJoinCallFromCard,
                              );
                            } else {
                              final isGrouped = !showDatePill &&
                                  prev != null &&
                                  prev.kind != 'system' &&
                                  prev.senderId == msg.senderId &&
                                  (msg.createdAt - prev.createdAt).abs() <
                                      300000 &&
                                  msg.replyToId == null;
                              final isSelf = msg.senderId == widget.selfUser.id;
                              final sender = isSelf
                                  ? widget.selfUser
                                  : widget.partnerUser;
                              final isReadByPartner =
                                  isSelf && msg.id <= widget.partnerLastReadId;

                              Message? replied;
                              if (msg.replyToId != null) {
                                for (final m in widget.messages) {
                                  if (m.id == msg.replyToId) {
                                    replied = m;
                                    break;
                                  }
                                }
                              }

                              // Swipe-Right-to-Reply wrapper with haptic snap!
                              rowWidget = Dismissible(
                                key: ValueKey<String>('msg_${msg.id}'),
                                direction: DismissDirection.startToEnd,
                                dismissThresholds: const {
                                  DismissDirection.startToEnd: 0.16,
                                },
                                confirmDismiss: (_) async {
                                  HapticFeedback.mediumImpact();
                                  setState(() {
                                    _editingMessage = null;
                                    _replyingTo = msg;
                                  });
                                  return false;
                                },
                                background: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: s.md),
                                    child: Icon(
                                      Icons.reply_rounded,
                                      color: c.accentPrimary,
                                    ),
                                  ),
                                ),
                                child: _MessageItem(
                                  message: msg,
                                  sender: sender,
                                  isSelf: isSelf,
                                  isGrouped: isGrouped,
                                  isReadByPartner: isReadByPartner,
                                  useWaBubbles: useWaBubbles,
                                  repliedMessage: replied,
                                  resolveMediaUrl: widget.resolveMediaUrl,
                                  mediaHeaders: widget.mediaHeaders,
                                  onReply: () => setState(() {
                                    _editingMessage = null;
                                    _replyingTo = msg;
                                  }),
                                  onEdit: isSelf && msg.kind == 'text'
                                      ? () {
                                          setState(() {
                                            _replyingTo = null;
                                            _editingMessage = msg;
                                            _composer.text = msg.body;
                                          });
                                        }
                                      : null,
                                  onToggleReaction: (emoji) {
                                    HapticFeedback.selectionClick();
                                    widget.onToggleReaction(msg.id, emoji);
                                  },
                                  onTogglePin: () => widget.onTogglePin(msg.id),
                                  onDelete: isSelf
                                      ? () => widget.onDeleteMessage(msg.id)
                                      : null,
                                  onSaveToMemories: msg.media != null &&
                                          msg.kind != 'voice' &&
                                          widget.onSaveMediaToMemories != null
                                      ? () => widget.onSaveMediaToMemories!(msg)
                                      : null,
                                ),
                              );
                            }

                            if (!showDatePill) return rowWidget;
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: s.sm),
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: s.sm,
                                      vertical: s.xxs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.bgSurface.withValues(alpha: 0.92),
                                      borderRadius: s.radiusPill,
                                      border: Border.all(
                                        color: c.borderHairline,
                                      ),
                                    ),
                                    child: Text(
                                      _dateDividerLabel(msg.createdAt),
                                      style: t.overline.copyWith(
                                        color: c.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                rowWidget,
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                        if (_showScrollToBottom)
                          Positioned(
                            right: s.md,
                            bottom: s.md,
                            child: Semantics(
                              button: true,
                              label: 'Ke pesan terbaru',
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Material(
                                    color: c.bgSurface,
                                    elevation: 4,
                                    shape: CircleBorder(
                                      side: BorderSide(color: c.borderHairline),
                                    ),
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        _scrollToBottom();
                                      },
                                      child: SizedBox(
                                        width: 44,
                                        height: 44,
                                        child: Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          color: c.accentPrimary,
                                          size: 26,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_unreadBelowCount > 0)
                                    Positioned(
                                      right: -2,
                                      top: -6,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.accentPrimary,
                                          borderRadius: s.radiusPill,
                                        ),
                                        child: Text(
                                          _unreadBelowCount > 99
                                              ? '99+'
                                              : '$_unreadBelowCount',
                                          style: t.overline.copyWith(
                                            color: c.accentOnPrimary,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),

            // Partner typing indicator
            if (widget.partnerTyping)
              Padding(
                padding: EdgeInsets.fromLTRB(s.md, 0, s.md, s.xxs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: s.sm,
                      vertical: s.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: c.bgSurface.withValues(alpha: 0.92),
                      borderRadius: s.radiusPill,
                    ),
                    child: Text(
                      '${widget.partnerUser.displayName} lagi ngetik...',
                      style: t.bodySm.copyWith(
                        fontStyle: FontStyle.italic,
                        color: c.accentPartner,
                      ),
                    ),
                  ),
                ),
              ),

            // Reply / Edit Banner
            if (_replyingTo != null || _editingMessage != null)
              Container(
                padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
                decoration: BoxDecoration(
                  color: c.bgRail,
                  border: Border(top: BorderSide(color: c.borderHairline)),
                ),
                child: Row(
                  children: [
                    Icon(
                      _editingMessage != null
                          ? Icons.edit_outlined
                          : Icons.reply_rounded,
                      size: 16,
                      color: c.accentPrimary,
                    ),
                    SizedBox(width: s.xs),
                    Expanded(
                      child: Text(
                        _editingMessage != null
                            ? 'Mengedit pesan: ${_editingMessage!.body}'
                            : 'Membalas: ${_replyingTo!.body.isNotEmpty ? _replyingTo!.body : "Media"}',
                        style: t.bodySm,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Batal',
                      onPressed: () {
                        setState(() {
                          _replyingTo = null;
                          if (_editingMessage != null) {
                            _editingMessage = null;
                            _composer.clear();
                          }
                        });
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),

            // 12-Sticker Kopi & Mochi Tray
            if (_showStickerTray)
              KopiMochiStickerTray(onSelectSticker: _sendSticker),

            // Unified WhatsApp-Style Floating Pill Composer + Live Voice Note Bar
            Container(
              padding: EdgeInsets.fromLTRB(s.sm, s.xs, s.sm, s.sm),
              color: c.bgCanvas.withValues(alpha: 0.72),
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: s.chatMaxWidth),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: widget.voiceRecorder.isRecording,
                      builder: (context, recording, _) {
                        if (recording) {
                          return _buildVoiceRecordingBar(context);
                        }
                        return _buildTextComposerBar(context, isMobile);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVoiceRecordingBar(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: s.radiusPill,
        border: Border.all(color: c.statusDanger.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: AppCopy.voiceNoteCancelLabel,
            onPressed: _cancelVoiceRecording,
            icon: Icon(Icons.delete_outline_rounded, color: c.statusDanger),
          ),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: c.statusDanger,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: s.xs),
          ValueListenableBuilder<int>(
            valueListenable: widget.voiceRecorder.elapsedMs,
            builder: (_, ms, __) {
              final sec = ms ~/ 1000;
              final m = sec ~/ 60;
              final rem = (sec % 60).toString().padLeft(2, '0');
              return Text('$m:$rem', style: t.monoMd);
            },
          ),
          SizedBox(width: s.sm),
          Expanded(
            child: RepaintBoundary(
              child: SizedBox(
                height: 26,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _liveAmps.map((amp) {
                    return Container(
                      width: 3,
                      height: (24 * amp).clamp(4.0, 24.0),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: c.accentPrimary,
                        borderRadius: s.radiusPill,
                      ),
                    );
                  }).toList(growable: false),
                ),
              ),
            ),
          ),
          SizedBox(width: s.xs),
          Semantics(
            button: true,
            label: 'Kirim pesan suara',
            child: FilledButton(
              onPressed: _finishVoiceRecording,
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: EdgeInsets.all(s.sm),
              ),
              child: const Icon(Icons.send_rounded, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextComposerBar(BuildContext context, bool isMobile) {
    final c = context.colors;
    final s = context.space;
    final hasText = _composer.text.trim().isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Single unified floating pill: [Stiker] [Input] [Galeri] [Kamera]
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: c.borderHairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Stiker Kopi & Mochi',
                  onPressed: () =>
                      setState(() => _showStickerTray = !_showStickerTray),
                  icon: Icon(
                    _showStickerTray
                        ? Icons.keyboard_rounded
                        : Icons.sentiment_satisfied_alt_outlined,
                    color:
                        _showStickerTray ? c.accentPrimary : c.textSecondary,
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
                    onChanged: (val) {
                      _setTyping(val.trim().isNotEmpty);
                      setState(() {});
                    },
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Pesan di #${widget.channel.name}...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: s.xxs,
                        vertical: s.sm,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Pilih foto galeri',
                  onPressed: _sending
                      ? null
                      : () => _pickEditAndSendPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_outlined, size: 21),
                ),
                if (isMobile)
                  IconButton(
                    tooltip: 'Kamera / BeReal 2 Kamera',
                    onPressed: _sending ? null : _openMobileCameraMenu,
                    icon: const Icon(Icons.camera_alt_outlined, size: 21),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(width: s.xs),

        // Dynamic circular primary action: Send ➤ when text present, Mic 🎙️ when empty
        Semantics(
          button: true,
          label: hasText ? 'Kirim pesan' : AppCopy.voiceNoteHoldHint,
          child: FilledButton(
            onPressed: _sending
                ? null
                : (hasText ? _send : _startVoiceRecording),
            style: FilledButton.styleFrom(
              shape: const CircleBorder(),
              padding: EdgeInsets.all(s.sm),
              minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
            ),
            child: Icon(
              hasText ? Icons.send_rounded : Icons.mic_rounded,
              size: 21,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openMobileCameraMenu() async {
    final bridge = widget.beRealCamera;
    if (bridge == null || !bridge.isSupported) {
      await _pickEditAndSendPhoto(ImageSource.camera);
      return;
    }
    await showModalBottomSheet<void>(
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
              subtitle: const Text('Jepret kamera belakang + depan sekaligus'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_captureAndSendBeReal());
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Kamera Biasa (1 Foto + Studio)'),
              subtitle: const Text('Edit filter, teks, stiker IG Stories & potong'),
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_pickEditAndSendPhoto(ImageSource.camera));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _captureAndSendBeReal() async {
    final bridge = widget.beRealCamera;
    if (_sending || bridge == null) return;
    final res = await launchBeRealCaptureFlow(
      context,
      cameraBridge: bridge,
      mode: PhotoEditorMode.chat,
      submitLabel: 'Kirim BeReal',
      captionHint: 'Tulis keterangan di #${widget.channel.name}...',
    );
    if (res == null || !mounted) return;
    setState(() => _sending = true);
    try {
      await widget.onSendPhoto(
        res.primaryFile,
        secondaryFile: res.secondaryFile,
        caption: res.caption,
      );
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

/// Discord-style Live Call Card & Call Log inside `# obrolan`.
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
          color: isActive ? c.accentSoft.withValues(alpha: 0.85) : c.bgSurface,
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
                child: const Text('Gabung'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MessageItem extends StatelessWidget {
  const _MessageItem({
    required this.message,
    required this.sender,
    required this.isSelf,
    required this.isGrouped,
    required this.isReadByPartner,
    required this.useWaBubbles,
    required this.repliedMessage,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onReply,
    required this.onToggleReaction,
    required this.onTogglePin,
    this.onEdit,
    this.onDelete,
    this.onSaveToMemories,
  });

  final Message message;
  final UserProfile sender;
  final bool isSelf;
  final bool isGrouped;
  final bool isReadByPartner;
  final bool useWaBubbles;
  final Message? repliedMessage;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final VoidCallback onReply;
  final VoidCallback? onEdit;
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

    if (useWaBubbles) {
      return _buildWhatsAppBubble(context, c, s, t, timeStr, sticker);
    }
    return _buildDiscordRow(context, c, s, t, timeStr, sticker);
  }

  Widget _buildWhatsAppBubble(
    BuildContext context,
    AppColorsExtension c,
    AppSpacingExtension s,
    AppTypographyExtension t,
    String timeStr,
    KopiMochiStickerSpec? sticker,
  ) {
    final bubbleRadius = BorderRadius.only(
      topLeft: Radius.circular(isSelf || isGrouped ? 16 : 4),
      topRight: Radius.circular(!isSelf || isGrouped ? 16 : 4),
      bottomLeft: const Radius.circular(16),
      bottomRight: const Radius.circular(16),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (repliedMessage != null)
          Container(
            margin: EdgeInsets.only(bottom: s.xs),
            padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: s.xxs),
            decoration: BoxDecoration(
              color: c.bgCanvas.withValues(alpha: 0.45),
              borderRadius: s.radiusSm,
              border: Border(
                left: BorderSide(color: c.accentPrimary, width: 2.5),
              ),
            ),
            child: Text(
              repliedMessage!.body.isNotEmpty
                  ? repliedMessage!.body
                  : 'Media',
              style: t.bodySm.copyWith(fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (sticker != null)
          KopiMochiStickerWidget(spec: sticker, size: 124)
        else if (message.kind == 'voice' && message.media != null)
          VoiceNoteBubble(
            media: message.media!,
            resolveMediaUrl: resolveMediaUrl,
            mediaHeaders: mediaHeaders,
            isSelf: isSelf,
          )
        else ...[
          if (message.media != null)
            Padding(
              padding: EdgeInsets.only(
                bottom: message.body.isNotEmpty ? s.xs : 0,
              ),
              child: message.isBeReal && message.secondaryMedia != null
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: BeRealPhotoCard(
                        primaryUrl: resolveMediaUrl(
                          message.media!.thumbUrl ?? message.media!.url,
                        ),
                        secondaryUrl: resolveMediaUrl(
                          message.secondaryMedia!.thumbUrl ??
                              message.secondaryMedia!.url,
                        ),
                        headers: mediaHeaders,
                        aspectRatio: 4 / 5,
                        borderRadius: 12,
                        onTapMain: () => _openPhotoPreview(context),
                      ),
                    )
                  : GestureDetector(
                      onTap: () => _openPhotoPreview(context),
                      child: ClipRRect(
                        borderRadius: s.radiusMd,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 260,
                            maxHeight: 240,
                          ),
                          child: Image.network(
                            resolveMediaUrl(
                              message.media!.thumbUrl ?? message.media!.url,
                            ),
                            headers: mediaHeaders,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              padding: EdgeInsets.all(s.sm),
                              color: c.bgCanvas,
                              child: Text(
                                message.media!.originalName,
                                style: t.bodySm,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          if (message.body.isNotEmpty) Text(message.body, style: t.bodyMd),
        ],
        SizedBox(height: s.xxs),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.isPinned) ...[
              Icon(Icons.push_pin_rounded, size: 11, color: c.accentPrimary),
              const SizedBox(width: 3),
            ],
            if (message.editedAt != null) ...[
              Text(
                AppCopy.editedLabel,
                style: t.overline.copyWith(fontSize: 10),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              timeStr,
              style: t.monoSm.copyWith(fontSize: 10.5, color: c.textMuted),
            ),
            if (isSelf) ...[
              const SizedBox(width: 4),
              Icon(
                isReadByPartner ? Icons.done_all_rounded : Icons.done_rounded,
                size: 14,
                color: isReadByPartner ? c.accentPrimary : c.textMuted,
              ),
            ],
          ],
        ),
      ],
    );

    return Padding(
      padding: EdgeInsets.only(
        top: isGrouped ? 2 : s.xs,
        bottom: 2,
        left: isSelf ? 48 : 0,
        right: isSelf ? 0 : 48,
      ),
      child: Align(
        alignment: isSelf ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onDoubleTap: () => onToggleReaction('\u2764\uFE0F'),
          onLongPress: () => _showMessageActions(context),
          child: Column(
            crossAxisAlignment:
                isSelf ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding: sticker != null
                    ? EdgeInsets.all(s.xxs)
                    : EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
                decoration: sticker != null
                    ? null
                    : BoxDecoration(
                        color: isSelf ? c.selfBubbleBg : c.partnerBubbleBg,
                        borderRadius: bubbleRadius,
                        border: Border.all(
                          color: isSelf
                              ? c.accentPrimary.withValues(alpha: 0.22)
                              : c.borderHairline,
                        ),
                      ),
                child: content,
              ),
              if (message.reactions.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: s.xxs),
                  child: _ReactionsWrap(
                    reactions: message.reactions,
                    onTap: onToggleReaction,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiscordRow(
    BuildContext context,
    AppColorsExtension c,
    AppSpacingExtension s,
    AppTypographyExtension t,
    String timeStr,
    KopiMochiStickerSpec? sticker,
  ) {
    return GestureDetector(
      onDoubleTap: () => onToggleReaction('\u2764\uFE0F'),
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
                        if (isSelf) ...[
                          SizedBox(width: s.xxs),
                          Icon(
                            isReadByPartner
                                ? Icons.done_all_rounded
                                : Icons.done_rounded,
                            size: 14,
                            color:
                                isReadByPartner ? c.accentPrimary : c.textMuted,
                          ),
                        ],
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
                  else if (message.kind == 'voice' && message.media != null)
                    Padding(
                      padding: EdgeInsets.only(top: s.xs),
                      child: VoiceNoteBubble(
                        media: message.media!,
                        resolveMediaUrl: resolveMediaUrl,
                        mediaHeaders: mediaHeaders,
                        isSelf: isSelf,
                      ),
                    )
                  else if (message.body.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: isGrouped ? 0 : 2),
                      child: SelectableText(
                        message.editedAt != null
                            ? '${message.body} ${AppCopy.editedLabel}'
                            : message.body,
                        style: t.bodyMd,
                      ),
                    ),
                  if (message.media != null && message.kind != 'voice') ...[
                    SizedBox(height: s.xs),
                    if (message.isBeReal && message.secondaryMedia != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: BeRealPhotoCard(
                          primaryUrl: resolveMediaUrl(
                            message.media!.thumbUrl ?? message.media!.url,
                          ),
                          secondaryUrl: resolveMediaUrl(
                            message.secondaryMedia!.thumbUrl ??
                                message.secondaryMedia!.url,
                          ),
                          headers: mediaHeaders,
                          aspectRatio: 4 / 5,
                          borderRadius: 12,
                          onTapMain: () => _openPhotoPreview(context),
                        ),
                      )
                    else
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
                            ),
                          ),
                        ),
                      ),
                  ],
                  if (message.reactions.isNotEmpty) ...[
                    SizedBox(height: s.xs),
                    _ReactionsWrap(
                      reactions: message.reactions,
                      onTap: onToggleReaction,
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
    await PhotoLightbox.show(
      context,
      headers: mediaHeaders,
      items: [
        LightboxPhotoItem(
          url: resolveMediaUrl(media.url),
          secondaryUrl: message.secondaryMedia != null
              ? resolveMediaUrl(message.secondaryMedia!.url)
              : null,
          caption: message.body,
          subtitle: message.createdAt > 0
              ? DateFormat('d MMM yyyy, HH:mm').format(
                  DateTime.fromMillisecondsSinceEpoch(message.createdAt),
                )
              : media.originalName,
          actionLabel: onSaveToMemories != null ? 'Simpan ke Memori' : null,
          onAction: onSaveToMemories != null
              ? () => unawaited(onSaveToMemories!())
              : null,
        ),
      ],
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
                if (message.body.isNotEmpty &&
                    !message.body.startsWith(kStickerPrefix))
                  ListTile(
                    leading: const Icon(Icons.copy_rounded),
                    title: Text('Salin teks', style: t.bodyMd),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Clipboard.setData(ClipboardData(text: message.body));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(AppCopy.copiedToClipboard),
                        ),
                      );
                    },
                  ),
                if (onEdit != null && !message.body.startsWith(kStickerPrefix))
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: Text('Edit pesan', style: t.bodyMd),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      onEdit!();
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

class _ReactionsWrap extends StatelessWidget {
  const _ReactionsWrap({required this.reactions, required this.onTap});

  final List<ReactionSummary> reactions;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    return Wrap(
      spacing: s.xs,
      runSpacing: s.xxs,
      children: reactions.map((r) {
        return InkWell(
          borderRadius: s.radiusPill,
          onTap: () => onTap(r.emoji),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: 3),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: s.radiusPill,
              border: Border.all(color: c.borderHairline),
            ),
            child: Text('${r.emoji} ${r.userIds.length}', style: t.labelSm),
          ),
        );
      }).toList(growable: false),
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
