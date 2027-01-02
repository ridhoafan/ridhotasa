import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/network/session_store.dart';
import '../../core/rtc/rtc.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../screens/auth_screen.dart';
import '../screens/chat_view.dart';
import '../screens/customization_screen.dart';
import '../screens/ruang_berdua_view.dart';
import '../screens/spaces_view.dart';
import '../state/app_controller.dart';
import '../widgets/bereal_preview_screen.dart';
import '../widgets/create_channel_dialog.dart';
import '../widgets/in_app_call_miniplayer.dart';
import '../widgets/ldr_delights_widgets.dart';
import '../widgets/locket_send_sheet.dart';
import '../widgets/partner_presence_card.dart';
import '../widgets/photo_editor_screen.dart';
import '../widgets/tech_inspector_drawer.dart';
import '../widgets/updater_widgets.dart';

enum _DesktopSection { channel, checklist, milestones, ruang }

/// Responsive **WhatsApp × Discord** root shell for `ridhotasa` v1.2.0:
/// - `>= 1024dp`: Windows Desktop 2-pane cozy split + Cinema Mode + shortcuts
/// - `< 1024dp` Portrait: Single `56dp` WhatsApp×Discord AppBar + Discord Slide-Out
///   Left Drawer + Persistent Voice Room Floating Dock + 3-Tab Bottom Nav (`Obrolan`, `Ruang`, `Kita`)
/// - Landscape while in call/nobar: full-bleed auto-Cinema / Split-Frame Mode
/// - Android System PiP: 100% full-bleed video with zero chrome
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  StreamSubscription<String>? _toastSub;
  StreamSubscription<String>? _openChatSub;
  StreamSubscription<void>? _openMemoriesSub;
  StreamSubscription<void>? _openLocketSub;
  StreamSubscription<void>? _openBeRealSub;
  StreamSubscription<Uri?>? _widgetClickSub;

  final ValueNotifier<int> _chatSearchTrigger = ValueNotifier<int>(0);
  final ValueNotifier<int> _chatMediaTrigger = ValueNotifier<int>(0);

  // Desktop navigation state
  _DesktopSection _desktopSection = _DesktopSection.channel;
  bool _railCollapsed = false;
  bool _desktopChatDrawerOpen = false;

  // Mobile navigation state (0 = Obrolan, 1 = Ruang, 2 = Kita)
  int _mobileTabIndex = 0;
  int _kitaSegment = 0; // 0 = Memori & Locket (default!), 1 = Watchlist, 2 = Checklist, 3 = Momen

  @override
  void initState() {
    super.initState();
    final ctrl = widget.controller;
    _toastSub = ctrl.toastStream.listen((msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    });

    if (!ctrl.previewMode) {
      _openChatSub = ctrl.platform.notifications.onOpenChatRequested.listen((
        channelId,
      ) {
        if (!mounted) return;
        setState(() {
          _desktopSection = _DesktopSection.channel;
          _mobileTabIndex = 0;
        });
        unawaited(ctrl.selectChannel(channelId));
      });
      _openMemoriesSub =
          ctrl.platform.notifications.onOpenMemoriesRequested.listen((_) {
        if (!mounted || !ctrl.isAuthenticated) return;
        _navigateToMemories();
      });
      _openLocketSub =
          ctrl.platform.notifications.onOpenLocketRequested.listen((_) {
        if (!mounted || !ctrl.isAuthenticated) return;
        _navigateToMemories();
        unawaited(_openLocketSheet(context));
      });
      _openBeRealSub =
          ctrl.platform.notifications.onOpenBeRealRequested.listen((_) {
        if (!mounted || !ctrl.isAuthenticated) return;
        _navigateToMemories();
        unawaited(_launchDirectBeRealLocket(context));
      });
      _widgetClickSub = ctrl.platform.homeWidget.widgetClicks.listen((uri) {
        _handleWidgetDeepLink(uri);
      });
      unawaited(
        ctrl.platform.homeWidget.getInitialWidgetClick().then((uri) {
          if (mounted) _handleWidgetDeepLink(uri);
        }),
      );
    }
  }

  void _navigateToMemories() {
    final ctrl = widget.controller;
    setState(() {
      _mobileTabIndex = 2;
      _kitaSegment = 0;
      _desktopSection = _DesktopSection.channel;
    });
    for (final ch in ctrl.channels) {
      if (ch.kind == 'memories' || ch.id == 'memori') {
        unawaited(ctrl.selectChannel(ch.id));
        break;
      }
    }
  }

  void _handleWidgetDeepLink(Uri? uri) {
    if (uri == null || !widget.controller.isAuthenticated) return;
    final raw = uri.toString().toLowerCase();
    if (raw.contains('bereal')) {
      _navigateToMemories();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_launchDirectBeRealLocket(context));
      });
    } else if (raw.contains('locket')) {
      _navigateToMemories();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openLocketSheet(context));
      });
    } else if (raw.contains('memories') || raw.contains('memori')) {
      _navigateToMemories();
    } else if (raw.contains('ruang') || raw.contains('room')) {
      setState(() {
        _desktopSection = _DesktopSection.ruang;
        _mobileTabIndex = 1;
      });
    }
  }

  Future<void> _launchDirectBeRealLocket(BuildContext context) async {
    final ctrl = widget.controller;
    final res = await launchBeRealCaptureFlow(
      context,
      cameraBridge: ctrl.platform.beRealCamera,
      mode: PhotoEditorMode.locket,
      submitLabel: 'Kirim Locket',
      captionHint: 'Lagi ngapain sekarang?',
    );
    if (res != null) {
      await ctrl.sendLocketPhoto(
        res.primaryFile,
        res.caption,
        secondaryFile: res.secondaryFile,
      );
    }
  }

  @override
  void dispose() {
    _toastSub?.cancel();
    _openChatSub?.cancel();
    _openMemoriesSub?.cancel();
    _openLocketSub?.cancel();
    _openBeRealSub?.cancel();
    _widgetClickSub?.cancel();
    _chatSearchTrigger.dispose();
    _chatMediaTrigger.dispose();
    super.dispose();
  }

  bool _isTextInputFocused() {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return false;
    final ctx = focused.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Channel _resolvedChatChannel() {
    final ctrl = widget.controller;
    if (ctrl.activeChannel != null && ctrl.activeChannel!.kind == 'chat') {
      return ctrl.activeChannel!;
    }
    return ctrl.channels.firstWhere(
      (c) => c.kind == 'chat',
      orElse: () => const Channel(
        id: 'obrolan',
        slug: 'obrolan',
        name: 'obrolan',
        kind: 'chat',
        icon: 'chat_bubble',
        isSystem: true,
        position: 0,
        createdAt: 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        if (!ctrl.hydrated) {
          return Scaffold(
            backgroundColor: context.colors.bgCanvas,
            body: const Center(
              child: MochiKopiPair(width: 180, height: 112),
            ),
          );
        }

        if (!ctrl.isAuthenticated) {
          return AuthScreen(
            initialServerUrl: ctrl.serverUrl,
            slots: ctrl.slots,
            loadingSlots: ctrl.loadingSlots,
            submitting: ctrl.authSubmitting,
            errorMessage: ctrl.authError,
            onRefreshSlots: ctrl.refreshAuthSlots,
            onLogin: ctrl.login,
            onPair: ctrl.pairWithCode,
          );
        }

        // System PiP mode renders RuangBerduaView full-bleed with zero app chrome
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final call = ctrl.rtc.state.value;
            if (call.inRoom) {
              // NEVER kill an active call on Android Back / Samsung swipe-back!
              final hasVideo = call.remoteCameraActive ||
                  call.remoteScreenActive ||
                  call.camOn ||
                  call.screenOn;
              if (hasVideo) {
                unawaited(() async {
                  final entered = await ctrl.platform.pip.enterPip();
                  if (!entered) {
                    await ctrl.platform.pip.moveToBackground();
                  }
                }());
              } else {
                unawaited(ctrl.platform.pip.moveToBackground());
              }
              return;
            }
            if (_mobileTabIndex != 0) {
              setState(() => _mobileTabIndex = 0);
              return;
            }
            unawaited(ctrl.platform.pip.moveToBackground());
          },
          child: ValueListenableBuilder<bool>(
            valueListenable: ctrl.platform.pip.isInPipMode,
            builder: (context, inPip, _) {
              if (inPip) {
                return Scaffold(
                  backgroundColor: context.colors.bgCanvas,
                  body: RuangBerduaView(controller: ctrl, forceSystemPip: true),
                );
              }

              return CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(
                  LogicalKeyboardKey.keyD,
                  control: true,
                  shift: true,
                ): ctrl.toggleTechInspectorShortcut,
                const SingleActivator(LogicalKeyboardKey.keyF): () {
                  if (!_isTextInputFocused() && ctrl.rtc.state.value.inRoom) {
                    ctrl.cinemaMode.value = !ctrl.cinemaMode.value;
                  }
                },
                const SingleActivator(LogicalKeyboardKey.keyM): () {
                  if (!_isTextInputFocused() && ctrl.rtc.state.value.inRoom) {
                    unawaited(ctrl.toggleMuteWithFx());
                  }
                },
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (ctrl.cinemaMode.value) {
                    ctrl.cinemaMode.value = false;
                  } else if (ctrl.techInspectorOpen.value) {
                    ctrl.setTechInspectorOpen(false);
                  }
                },
              },
              child: Focus(
                autofocus: true,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        // Bulletproof Android PiP fallback: if window shrinks to
                        // PiP dimensions while inRoom, render ONLY full-bleed
                        // partner video even if OEM delays onPictureInPictureModeChanged!
                        if (ctrl.rtc.state.value.inRoom &&
                            (constraints.maxWidth < 300 ||
                                constraints.maxHeight < 320)) {
                          return Scaffold(
                            backgroundColor: context.colors.bgCanvas,
                            body: RuangBerduaView(
                              controller: ctrl,
                              forceSystemPip: true,
                            ),
                          );
                        }

                        final isDesktop = constraints.maxWidth >= 1024;
                        final isMobileLandscape = !isDesktop &&
                            constraints.maxWidth > constraints.maxHeight &&
                            constraints.maxHeight < 620;

                        if (isDesktop) {
                          return _buildDesktopLayout(context);
                        }
                        return _buildMobileLayout(
                          context,
                          isLandscape: isMobileLandscape,
                        );
                      },
                    ),

                    // Global Incoming Call Full-Screen Overlay
                    ValueListenableBuilder<CallIncomingPayload?>(
                      valueListenable: ctrl.incomingCall,
                      builder: (context, ring, _) {
                        if (ring == null) return const SizedBox.shrink();
                        return IncomingCallOverlay(
                          ring: ring,
                          onAcceptVoice: () =>
                              ctrl.acceptIncomingCall(withCamera: false),
                          onAcceptVideo: () =>
                              ctrl.acceptIncomingCall(withCamera: true),
                          onDecline: ctrl.rejectIncomingCall,
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
            },
          ),
        );
      },
    );
  }

  // ===========================================================================
  // WINDOWS DESKTOP SPLIT LAYOUT (>= 1024dp)
  // ===========================================================================

  Widget _buildDesktopLayout(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final ctrl = widget.controller;

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: ValueListenableBuilder<bool>(
        valueListenable: ctrl.cinemaMode,
        builder: (context, isCinema, _) {
          return Row(
            children: [
              if (!isCinema)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: _railCollapsed
                      ? s.desktopCompactRailWidth
                      : s.desktopRailWidth,
                  decoration: BoxDecoration(
                    color: c.bgRail,
                    border: Border(right: BorderSide(color: c.borderHairline)),
                  ),
                  child: _buildDesktopRail(context),
                ),

              Expanded(
                child: Column(
                  children: [
                    if (!isCinema)
                      InAppUpdateBanner(
                        progressListenable: ctrl.updateProgress,
                        onOpenSheet: () => _openUpdateSheet(context),
                      ),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Row(
                            children: [
                              Expanded(child: _buildDesktopMainStage(context)),
                              if (_desktopSection == _DesktopSection.ruang &&
                                  _desktopChatDrawerOpen &&
                                  !isCinema)
                                Container(
                                  width: s.desktopChatDrawerWidth,
                                  decoration: BoxDecoration(
                                    color: c.bgCanvas,
                                    border: Border(
                                      left: BorderSide(color: c.borderHairline),
                                    ),
                                  ),
                                  child:
                                      _buildActiveChat(context, compact: true),
                                ),
                            ],
                          ),
                          if (_desktopSection != _DesktopSection.ruang)
                            InAppCallMiniplayer(
                              controller: ctrl,
                              onReturnToRoom: () => setState(
                                () => _desktopSection = _DesktopSection.ruang,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              ValueListenableBuilder<bool>(
                valueListenable: ctrl.techInspectorOpen,
                builder: (context, open, _) {
                  if (!open) return const SizedBox.shrink();
                  return SizedBox(
                    width: s.inspectorWidth,
                    child: TechInspectorPanel(
                      telemetryListenable: ctrl.rtc.telemetry.snapshot,
                      wsRttListenable: ctrl.ws.rttMs,
                      onClose: () => ctrl.setTechInspectorOpen(false),
                      onRequestIceRestart: () => ctrl.rtc.triggerIceRestart(),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDesktopRail(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final self = ctrl.selfUser!;
    final partner = ctrl.partnerUser!;
    final snap = ctrl.widgetSnapshot;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(s.md, s.sm, s.xs, s.sm),
            child: Row(
              children: [
                if (!_railCollapsed)
                  Expanded(
                    child: Text(
                      AppCopy.appName,
                      style: t.displayMd.copyWith(color: c.accentPrimary),
                    ),
                  ),
                IconButton(
                  tooltip: _railCollapsed ? 'Lebarkan bilah' : 'Kecilkan bilah',
                  onPressed: () =>
                      setState(() => _railCollapsed = !_railCollapsed),
                  icon: Icon(
                    _railCollapsed
                        ? Icons.chevron_right_rounded
                        : Icons.chevron_left_rounded,
                  ),
                ),
              ],
            ),
          ),

          if (!_railCollapsed)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.sm),
              child: PartnerPresenceCard(
                partner: partner,
                inVoiceRoom: ctrl.rtc.state.value.partnerInRoom ||
                    (snap?.inVoiceRoom ?? false),
                dayCount: snap?.dayCount ?? 0,
                pinnedNote: snap?.pinnedNote ?? '',
                resolveMediaUrl: ctrl.api.resolveUrl,
                mediaHeaders: ctrl.api.authHeaders(),
                onSendKangen: ctrl.sendKangen,
                onTapCard: () =>
                    setState(() => _desktopSection = _DesktopSection.ruang),
              ),
            ),

          SizedBox(height: s.md),

          if (!_railCollapsed)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.md),
              child: Row(
                children: [
                  Expanded(child: Text('RUANG KITA', style: t.overline)),
                  IconButton(
                    tooltip: AppCopy.createSpaceTitle,
                    onPressed: () => _openCreateChannelDialog(context),
                    icon: const Icon(Icons.add_rounded, size: 18),
                  ),
                ],
              ),
            ),

          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: s.xs),
              children: [
                ...ctrl.channels.map((ch) {
                  final selected = _desktopSection == _DesktopSection.channel &&
                      ctrl.activeChannelId == ch.id;
                  return _RailTile(
                    icon: iconDataForChannel(ch.icon, ch.kind),
                    label: '# ${ch.name}',
                    collapsed: _railCollapsed,
                    selected: selected,
                    onTap: () {
                      setState(() => _desktopSection = _DesktopSection.channel);
                      ctrl.selectChannel(ch.id);
                    },
                    trailing: (!_railCollapsed && !ch.isSystem)
                        ? PopupMenuButton<String>(
                            tooltip: 'Kelola ruang',
                            iconSize: 16,
                            onSelected: (action) {
                              if (action == 'rename') {
                                _openRenameChannelDialog(context, ch);
                              } else if (action == 'delete') {
                                ctrl.deleteCustomChannel(ch);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text('Ubah nama & ikon'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Hapus ruang'),
                              ),
                            ],
                          )
                        : null,
                  );
                }),
                _RailTile(
                  icon: Icons.checklist_rounded,
                  label: 'Checklist & Ide Kencan',
                  collapsed: _railCollapsed,
                  selected: _desktopSection == _DesktopSection.checklist,
                  onTap: () => setState(
                    () => _desktopSection = _DesktopSection.checklist,
                  ),
                ),
                _RailTile(
                  icon: Icons.event_available_rounded,
                  label: AppCopy.milestonesTitle,
                  collapsed: _railCollapsed,
                  selected: _desktopSection == _DesktopSection.milestones,
                  onTap: () => setState(
                    () => _desktopSection = _DesktopSection.milestones,
                  ),
                ),
                SizedBox(height: s.sm),
                if (!_railCollapsed)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: s.xs,
                      vertical: s.xxs,
                    ),
                    child: Text('SUARA & NOBAR', style: t.overline),
                  ),
                ValueListenableBuilder<RtcCallState>(
                  valueListenable: ctrl.rtc.state,
                  builder: (context, call, _) {
                    return _RailTile(
                      icon: call.inRoom
                          ? Icons.headphones_rounded
                          : Icons.headset_mic_outlined,
                      label: call.inRoom
                          ? '${AppCopy.roomTitle} \u00B7 Aktif'
                          : AppCopy.roomTitle,
                      collapsed: _railCollapsed,
                      selected: _desktopSection == _DesktopSection.ruang,
                      accentColor: call.inRoom ? c.statusOnline : null,
                      onTap: () => setState(
                        () => _desktopSection = _DesktopSection.ruang,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          ValueListenableBuilder<RtcCallState>(
            valueListenable: ctrl.rtc.state,
            builder: (context, call, _) {
              if (!call.inRoom || _railCollapsed) return const SizedBox.shrink();
              return Container(
                margin: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.xs),
                padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: s.radiusMd,
                  border: Border.all(
                    color: c.statusOnline.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      color: c.statusOnline,
                      size: 18,
                    ),
                    SizedBox(width: s.xs),
                    Expanded(
                      child: ValueListenableBuilder<int>(
                        valueListenable: ctrl.callDurationSeconds,
                        builder: (_, sec, __) => Text(
                          formatCallDuration(sec),
                          style: t.monoSm.copyWith(color: c.statusOnline),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: call.muted ? 'Nyalakan mic' : 'Bisukan mic',
                      onPressed: () => ctrl.toggleMuteWithFx(),
                      icon: Icon(
                        call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        size: 18,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Keluar Ruang',
                      onPressed: ctrl.leaveRuangBerdua,
                      icon: Icon(
                        Icons.call_end_rounded,
                        color: c.statusDanger,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          const Divider(),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: s.xs),
            child: Row(
              children: [
                InkWell(
                  borderRadius: s.radiusPill,
                  onTap: () => _openCustomizationStudio(context),
                  child: Padding(
                    padding: EdgeInsets.all(s.xxs),
                    child: MascotAvatarBadge(
                      character: mascotForUserSlot(self.id),
                      mood: mascotMoodFromPreset(self.statusPreset),
                      size: 36,
                    ),
                  ),
                ),
                if (!_railCollapsed) ...[
                  SizedBox(width: s.xs),
                  Expanded(
                    child: InkWell(
                      onTap: () => _openCustomizationStudio(context),
                      borderRadius: s.radiusSm,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: s.xxs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              self.displayName,
                              style: t.labelMd,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              AppCopy.statusLabel(self.statusPreset),
                              style: t.overline,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Ganti suasana tema (Senja / Tidur / Pagi)',
                    onPressed: ctrl.themeController.cycleTheme,
                    icon: const Icon(Icons.contrast_rounded, size: 18),
                  ),
                  IconButton(
                    tooltip: AppCopy.studioTitle,
                    onPressed: () => _openCustomizationStudio(context),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopMainStage(BuildContext context) {
    final ctrl = widget.controller;
    if (_desktopSection == _DesktopSection.ruang) {
      return RuangBerduaView(
        controller: ctrl,
        onToggleChatDrawer: () {
          ctrl.clearUnreadInCallChat();
          setState(() => _desktopChatDrawerOpen = !_desktopChatDrawerOpen);
        },
      );
    }
    if (_desktopSection == _DesktopSection.checklist) {
      return ChecklistView(
        items: ctrl.checklist,
        watchlist: ctrl.watchlist,
        onAdd: ctrl.addChecklistItem,
        onToggle: ctrl.toggleChecklistItem,
        onDelete: ctrl.deleteChecklistItem,
        onSendToChat: _sendIdeaToChat,
      );
    }
    if (_desktopSection == _DesktopSection.milestones) {
      return _buildMilestonesPane(context);
    }

    final active = ctrl.activeChannel;
    if (active == null) {
      return const CuteEmptyIllustration(
        kind: EmptyMascotKind.chat,
        message: AppCopy.emptyChat,
      );
    }

    return switch (active.kind) {
      'watchlist' => _buildWatchlist(context),
      'memories' => _buildMemories(context),
      _ => _buildActiveChat(context),
    };
  }

  // ===========================================================================
  // ANDROID MOBILE LAYOUT (WhatsApp × Discord Single 56dp AppBar + Drawer + Dock)
  // ===========================================================================

  Widget _buildMobileLayout(BuildContext context, {required bool isLandscape}) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final partner = ctrl.partnerUser!;

    Widget mobileBody;
    if (isLandscape && (ctrl.rtc.state.value.inRoom || _mobileTabIndex == 1)) {
      mobileBody = Scaffold(
        backgroundColor: c.bgCanvas,
        body: RuangBerduaView(
          controller: ctrl,
          isLandscapeCinema: true,
          onToggleChatDrawer: () => _openMobileInCallChatSheet(context),
        ),
      );
    } else {
      final activeChat = _resolvedChatChannel();
      final dayCount = ctrl.widgetSnapshot?.dayCount ?? 0;

      mobileBody = ValueListenableBuilder<bool>(
        valueListenable: ctrl.videoHudVisible,
        builder: (context, hudVisible, _) {
          final callNow = ctrl.rtc.state.value;
          final immersiveVideo = _mobileTabIndex == 1 &&
              callNow.inRoom &&
              callNow.remoteCameraActive &&
              !callNow.remoteScreenActive &&
              !callNow.screenOn &&
              !callNow.sleepMode &&
              !hudVisible;

          return Scaffold(
            backgroundColor: c.bgCanvas,
            drawer: _buildMobileDiscordDrawer(context),
            appBar: immersiveVideo
                ? null
                : PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Container(
            decoration: BoxDecoration(
              color: c.bgRail,
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 56,
                child: Row(
                  children: [
                    // 1. Discord Slide-Out Drawer Trigger
                    Builder(
                      builder: (drawerCtx) => Semantics(
                        button: true,
                        label: 'Buka menu ruang',
                        child: IconButton(
                          tooltip: 'Menu ruang',
                          onPressed: () => Scaffold.of(drawerCtx).openDrawer(),
                          icon: const Icon(Icons.menu_rounded),
                        ),
                      ),
                    ),

                    // 2. Partner Avatar + Channel / Section Title + Live Status
                    Expanded(
                      child: InkWell(
                        borderRadius: s.radiusMd,
                        onTap: () => setState(
                          () => _mobileTabIndex = _mobileTabIndex == 1 ? 0 : 1,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: s.xxs),
                          child: Row(
                            children: [
                              _buildCompactPartnerAvatar(
                                context,
                                partner: partner,
                                inRoom: ctrl.rtc.state.value.partnerInRoom ||
                                    (ctrl.widgetSnapshot?.inVoiceRoom ?? false),
                              ),
                              SizedBox(width: s.xs),
                              Expanded(
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: ctrl.partnerTyping,
                                  builder: (_, typing, __) {
                                    final titleText = switch (_mobileTabIndex) {
                                      0 => '# ${activeChat.name}',
                                      1 => AppCopy.roomTitle,
                                      _ => 'Ruang Kita',
                                    };
                                    final subtitleText = typing
                                        ? '${partner.displayName} mengetik...'
                                        : _mobileTabIndex == 2 && dayCount > 0
                                            ? 'Hari ke-$dayCount bersama'
                                            : partner.statusText.isNotEmpty
                                                ? partner.statusText
                                                : AppCopy.statusLabel(
                                                    partner.statusPreset,
                                                  );
                                    return Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          titleText,
                                          style: t.titleSm,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          subtitleText,
                                          style: t.overline.copyWith(
                                            color: typing
                                                ? c.accentPrimary
                                                : c.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // 3. Compact WhatsApp-style Actions (Call + Locket + More)
                    IconButton(
                      tooltip: 'Masuk Ruang Berdua',
                      onPressed: () {
                        setState(() => _mobileTabIndex = 1);
                        if (!ctrl.rtc.state.value.inRoom) {
                          unawaited(ctrl.joinRuangBerdua());
                        }
                      },
                      icon: const Icon(Icons.call_outlined, size: 21),
                    ),
                    IconButton(
                      tooltip: 'Kirim Foto Locket',
                      onPressed: () => _openLocketSheet(context),
                      icon: const Icon(Icons.camera_alt_outlined, size: 21),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Opsi lainnya',
                      icon: const Icon(Icons.more_vert_rounded, size: 21),
                      onSelected: (action) {
                        switch (action) {
                          case 'search':
                            _chatSearchTrigger.value++;
                          case 'media':
                            _chatMediaTrigger.value++;
                          case 'kangen':
                            unawaited(
                              ctrl.sendKangen(AppCopy.defaultKangen),
                            );
                          case 'bereal_prompt':
                            unawaited(ctrl.sendBeRealPrompt());
                          case 'studio':
                            unawaited(_openCustomizationStudio(context));
                        }
                      },
                      itemBuilder: (_) => [
                        if (_mobileTabIndex == 0) ...const [
                          PopupMenuItem(
                            value: 'search',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.search_rounded),
                              title: Text('Cari pesan'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'media',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.photo_library_outlined),
                              title: Text('Galeri media'),
                            ),
                          ),
                        ],
                        const PopupMenuItem(
                          value: 'bereal_prompt',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.flip_camera_android_rounded),
                            title: Text(AppCopy.beRealPromptCta),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'kangen',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.favorite_border_rounded),
                            title: Text('Kirim Kangen'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'studio',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.tune_rounded),
                            title: Text(AppCopy.studioTitle),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            InAppUpdateBanner(
              progressListenable: ctrl.updateProgress,
              onOpenSheet: () => _openUpdateSheet(context),
            ),
            Expanded(
              child: IndexedStack(
                index: _mobileTabIndex,
                children: [
                  _buildActiveChat(context, compact: true),
                  RuangBerduaView(
                    controller: ctrl,
                    onToggleChatDrawer: () =>
                        _openMobileInCallChatSheet(context),
                  ),
                  _buildMobileKitaTab(context),
                ],
              ),
            ),

            // Persistent Slim Voice Room Floating Dock (shown when partner is waiting inside;
            // active calls show the draggable InAppCallMiniplayer overlay instead!)
            ValueListenableBuilder<RtcCallState>(
              valueListenable: ctrl.rtc.state,
              builder: (context, call, _) {
                final partnerWaiting = !call.inRoom &&
                    (call.partnerInRoom ||
                        (ctrl.widgetSnapshot?.inVoiceRoom ?? false));
                if (!partnerWaiting || _mobileTabIndex == 1) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: EdgeInsets.fromLTRB(s.sm, s.xs, s.sm, s.xs),
                  child: Material(
                    color: c.bgSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: s.radiusPill,
                      side: BorderSide(
                        color: c.statusOnline.withValues(alpha: 0.55),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: s.radiusPill,
                      onTap: () => setState(() => _mobileTabIndex = 1),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.sm,
                          vertical: s.xxs,
                        ),
                        child: Row(
                          children: [
                            MascotAvatarBadge(
                              character: mascotForUserSlot(partner.id),
                              size: 32,
                              showPresenceDot: false,
                            ),
                            SizedBox(width: s.xs),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    partnerWaiting
                                        ? '${partner.displayName} di Ruang Berdua'
                                        : AppCopy.roomTitle,
                                    style: t.labelSm.copyWith(
                                      color: c.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (partnerWaiting)
                                    Text(
                                      'Ketuk Gabung untuk langsung ngobrol',
                                      style: t.overline.copyWith(
                                        color: c.statusOnline,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  else
                                    ValueListenableBuilder<int>(
                                      valueListenable: ctrl.callDurationSeconds,
                                      builder: (_, sec, __) => Text(
                                        formatCallDuration(sec),
                                        style: t.monoSm.copyWith(
                                          color: c.statusOnline,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (partnerWaiting)
                              FilledButton(
                                onPressed: () {
                                  setState(() => _mobileTabIndex = 1);
                                  unawaited(ctrl.joinRuangBerdua());
                                },
                                child: const Text('Gabung'),
                              )
                            else ...[
                              IconButton(
                                tooltip: call.muted
                                    ? 'Nyalakan mic'
                                    : 'Bisukan mic',
                                onPressed: () => ctrl.toggleMuteWithFx(),
                                icon: Icon(
                                  call.muted
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Keluar Ruang',
                                onPressed: ctrl.leaveRuangBerdua,
                                icon: Icon(
                                  Icons.call_end_rounded,
                                  color: c.statusDanger,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
            bottomNavigationBar: immersiveVideo
                ? null
                : Container(
                    decoration: BoxDecoration(
                      color: c.bgRail,
                      border: Border(top: BorderSide(color: c.borderHairline)),
                    ),
                    child: NavigationBar(
                      height: 62,
                      backgroundColor: c.bgRail,
                      indicatorColor: c.accentSoft,
                      selectedIndex: _mobileTabIndex,
                      onDestinationSelected: (idx) =>
                          setState(() => _mobileTabIndex = idx),
                      destinations: [
                        NavigationDestination(
                          icon: const Icon(Icons.chat_bubble_outline_rounded),
                          selectedIcon: Icon(
                            Icons.chat_bubble_rounded,
                            color: c.accentPrimary,
                          ),
                          label: 'Obrolan',
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.headset_mic_outlined),
                          selectedIcon: Icon(
                            Icons.headphones_rounded,
                            color: c.accentPrimary,
                          ),
                          label: 'Ruang',
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.favorite_border_rounded),
                          selectedIcon: Icon(
                            Icons.favorite_rounded,
                            color: c.accentPrimary,
                          ),
                          label: 'Kita',
                        ),
                      ],
                    ),
                  ),
          );
        },
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        mobileBody,
        if (!isLandscape && _mobileTabIndex != 1)
          InAppCallMiniplayer(
            controller: ctrl,
            onReturnToRoom: () => setState(() => _mobileTabIndex = 1),
          ),
        ValueListenableBuilder<bool>(
          valueListenable: ctrl.techInspectorOpen,
          builder: (context, open, _) {
            if (!open) return const SizedBox.shrink();
            return Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onTap: () => ctrl.setTechInspectorOpen(false),
                  child: ColoredBox(color: c.videoScrimLight),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: s.inspectorWidth),
                    child: TechInspectorPanel(
                      telemetryListenable: ctrl.rtc.telemetry.snapshot,
                      wsRttListenable: ctrl.ws.rttMs,
                      onClose: () => ctrl.setTechInspectorOpen(false),
                      onRequestIceRestart: () => ctrl.rtc.triggerIceRestart(),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildCompactPartnerAvatar(
    BuildContext context, {
    required UserProfile partner,
    required bool inRoom,
  }) {
    final c = context.colors;
    final ctrl = widget.controller;
    final dotColor = inRoom
        ? c.statusOnline
        : partner.statusPreset == 'sleep'
            ? c.accentPartner
            : partner.statusPreset == 'offline'
                ? c.textMuted
                : c.statusOnline;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (partner.avatarUrl != null && partner.avatarUrl!.isNotEmpty)
          CircleAvatar(
            radius: 17,
            backgroundColor: c.bgSurface,
            backgroundImage: NetworkImage(
              ctrl.api.resolveUrl(partner.avatarUrl!),
              headers: ctrl.api.authHeaders(),
            ),
          )
        else
          MascotAvatarBadge(
            character: mascotForUserSlot(partner.id),
            mood: mascotMoodFromPreset(partner.statusPreset),
            size: 34,
            showPresenceDot: false,
          ),
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              border: Border.all(color: c.bgRail, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  /// Discord-Style Slide-Out Left Drawer on Android Mobile.
  Widget _buildMobileDiscordDrawer(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final self = ctrl.selfUser!;
    final partner = ctrl.partnerUser!;
    final dayCount = ctrl.widgetSnapshot?.dayCount ?? 0;
    final pinned = ctrl.pinnedMilestone;
    final chatChannels = ctrl.channels
        .where((ch) => ch.kind == 'chat')
        .toList(growable: false);

    return Drawer(
      width: math.min(308, MediaQuery.sizeOf(context).width * 0.84),
      backgroundColor: c.bgRail,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Couple Header Banner
            Padding(
              padding: EdgeInsets.fromLTRB(s.md, s.md, s.md, s.sm),
              child: Container(
                padding: EdgeInsets.all(s.sm),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: s.radiusLg,
                  border: Border.all(color: c.borderHairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MascotAvatarBadge(
                          character: mascotForUserSlot(self.id),
                          mood: mascotMoodFromPreset(self.statusPreset),
                          size: 34,
                          showPresenceDot: false,
                        ),
                        SizedBox(width: s.xxs),
                        MascotAvatarBadge(
                          character: mascotForUserSlot(partner.id),
                          mood: mascotMoodFromPreset(partner.statusPreset),
                          size: 34,
                          showPresenceDot: false,
                        ),
                        SizedBox(width: s.xs),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      AppCopy.appName,
                                      style: t.titleSm.copyWith(
                                        color: c.accentPrimary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if ((ctrl.widgetSnapshot?.locketStreak
                                              ?.currentDays ??
                                          0) >
                                      0) ...[
                                    SizedBox(width: s.xs),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.accentSoft,
                                        borderRadius: s.radiusPill,
                                      ),
                                      child: Text(
                                        '🔥 ${ctrl.widgetSnapshot!.locketStreak!.currentDays}',
                                        style: t.overline.copyWith(
                                          color: c.accentPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                dayCount > 0
                                    ? 'Hari ke-$dayCount bersama'
                                    : '${self.displayName} & ${partner.displayName}',
                                style: t.overline,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (pinned != null) ...[
                      SizedBox(height: s.xs),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.xs,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: s.radiusPill,
                        ),
                        child: Text(
                          '${pinned.title} \u00B7 ${pinned.daysFromNow() >= 0 ? 'H-${pinned.daysFromNow()}' : 'Hari ke-${pinned.daysFromNow().abs()}'}',
                          style: t.labelSm.copyWith(color: c.accentPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: s.xs),
                children: [
                  // Voice Room Live Card
                  Padding(
                    padding: EdgeInsets.fromLTRB(s.xs, s.xs, s.xs, s.xxs),
                    child: Text('RUANG SUARA', style: t.overline),
                  ),
                  ValueListenableBuilder<RtcCallState>(
                    valueListenable: ctrl.rtc.state,
                    builder: (_, call, __) {
                      final active = call.inRoom || call.partnerInRoom;
                      return _RailTile(
                        icon: active
                            ? Icons.headphones_rounded
                            : Icons.headset_mic_outlined,
                        label: active
                            ? '${AppCopy.roomTitle} \u00B7 Aktif'
                            : AppCopy.roomTitle,
                        collapsed: false,
                        selected: _mobileTabIndex == 1,
                        accentColor: active ? c.statusOnline : null,
                        onTap: () {
                          Navigator.of(context).pop();
                          setState(() => _mobileTabIndex = 1);
                        },
                      );
                    },
                  ),

                  SizedBox(height: s.sm),

                  // Chat Channels Section
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: s.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('RUANG OBROLAN', style: t.overline),
                        ),
                        IconButton(
                          tooltip: AppCopy.createSpaceTitle,
                          onPressed: () {
                            Navigator.of(context).pop();
                            unawaited(_openCreateChannelDialog(context));
                          },
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                  ...chatChannels.map((ch) {
                    final selected = _mobileTabIndex == 0 &&
                        ctrl.activeChannelId == ch.id;
                    return GestureDetector(
                      onLongPress: ch.isSystem
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              unawaited(_openMobileChannelActions(context, ch));
                            },
                      child: _RailTile(
                        icon: iconDataForChannel(ch.icon, ch.kind),
                        label: '# ${ch.name}',
                        collapsed: false,
                        selected: selected,
                        onTap: () {
                          Navigator.of(context).pop();
                          setState(() => _mobileTabIndex = 0);
                          unawaited(ctrl.selectChannel(ch.id));
                        },
                      ),
                    );
                  }),

                  SizedBox(height: s.sm),

                  // Ruang Bareng Shortcuts (Memori & Locket first!)
                  Padding(
                    padding: EdgeInsets.fromLTRB(s.xs, s.xs, s.xs, s.xxs),
                    child: Text('RUANG BARENG', style: t.overline),
                  ),
                  _RailTile(
                    icon: Icons.photo_library_outlined,
                    label: 'Album Memori & Locket',
                    collapsed: false,
                    selected: _mobileTabIndex == 2 && _kitaSegment == 0,
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _mobileTabIndex = 2;
                        _kitaSegment = 0;
                      });
                    },
                  ),
                  _RailTile(
                    icon: Icons.movie_outlined,
                    label: 'Watchlist Nobar',
                    collapsed: false,
                    selected: _mobileTabIndex == 2 && _kitaSegment == 1,
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _mobileTabIndex = 2;
                        _kitaSegment = 1;
                      });
                    },
                  ),
                  _RailTile(
                    icon: Icons.checklist_rounded,
                    label: 'Checklist & Ide Kencan',
                    collapsed: false,
                    selected: _mobileTabIndex == 2 && _kitaSegment == 2,
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _mobileTabIndex = 2;
                        _kitaSegment = 2;
                      });
                    },
                  ),
                  _RailTile(
                    icon: Icons.event_available_rounded,
                    label: AppCopy.milestonesTitle,
                    collapsed: false,
                    selected: _mobileTabIndex == 2 && _kitaSegment == 3,
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _mobileTabIndex = 2;
                        _kitaSegment = 3;
                      });
                    },
                  ),
                ],
              ),
            ),

            const Divider(),

            // Sticky Self Profile + Studio Kustomisasi Trigger
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
              child: Row(
                children: [
                  MascotAvatarBadge(
                    character: mascotForUserSlot(self.id),
                    mood: mascotMoodFromPreset(self.statusPreset),
                    size: 36,
                    showPresenceDot: false,
                  ),
                  SizedBox(width: s.xs),
                  Expanded(
                    child: InkWell(
                      borderRadius: s.radiusSm,
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(_openCustomizationStudio(context));
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: s.xxs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              self.displayName,
                              style: t.labelMd,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              AppCopy.studioTitle,
                              style: t.overline.copyWith(
                                color: c.accentPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: AppCopy.studioTitle,
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(_openCustomizationStudio(context));
                    },
                    icon: const Icon(Icons.tune_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openMobileInCallChatSheet(BuildContext context) async {
    widget.controller.clearUnreadInCallChat();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                ctx.space.md,
                ctx.space.sm,
                ctx.space.xs,
                ctx.space.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Obrolan Saat Call', style: ctx.text.titleSm),
                  ),
                  IconButton(
                    tooltip: 'Tutup obrolan',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(child: _buildActiveChat(ctx, compact: true)),
          ],
        ),
      ),
    );
  }

  Future<void> _openMobileChannelActions(
    BuildContext context,
    Channel ch,
  ) async {
    final c = context.colors;
    final t = context.text;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('Ubah nama & ikon #${ch.name}', style: t.bodyMd),
              onTap: () {
                Navigator.of(ctx).pop();
                _openRenameChannelDialog(context, ch);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: c.statusDanger),
              title: Text(
                'Hapus ruang #${ch.name}',
                style: t.bodyMd.copyWith(color: c.statusDanger),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                widget.controller.deleteCustomChannel(ch);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileKitaTab(BuildContext context) {
    final s = context.space;
    final ctrl = widget.controller;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(s.sm, s.sm, s.sm, s.xs),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Memori')),
                ButtonSegment(value: 1, label: Text('Watchlist')),
                ButtonSegment(value: 2, label: Text('Checklist')),
                ButtonSegment(value: 3, label: Text('Momen')),
              ],
              selected: <int>{_kitaSegment},
              onSelectionChanged: (sel) =>
                  setState(() => _kitaSegment = sel.first),
            ),
          ),
        ),
        Expanded(
          child: switch (_kitaSegment) {
            0 => _buildMemories(context),
            1 => _buildWatchlist(context),
            2 => ChecklistView(
                items: ctrl.checklist,
                watchlist: ctrl.watchlist,
                onAdd: ctrl.addChecklistItem,
                onToggle: ctrl.toggleChecklistItem,
                onDelete: ctrl.deleteChecklistItem,
                onSendToChat: _sendIdeaToChat,
              ),
            _ => _buildMilestonesPane(context),
          },
        ),
      ],
    );
  }

  // ===========================================================================
  // SHARED VIEWS & MODAL LAUNCHERS
  // ===========================================================================

  void _sendIdeaToChat(String text) {
    final ctrl = widget.controller;
    final chat = _resolvedChatChannel();
    unawaited(ctrl.sendTextMessage(chat.id, text));
    setState(() {
      _desktopSection = _DesktopSection.channel;
      _mobileTabIndex = 0;
    });
    unawaited(ctrl.selectChannel(chat.id));
  }

  Widget _buildMilestonesPane(BuildContext context) {
    final ctrl = widget.controller;
    final s = context.space;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, 0),
          child: DailyMoodCard(
            selfUser: ctrl.selfUser!,
            partnerUser: ctrl.partnerUser!,
            onUpdateMood: ctrl.updateMyMood,
          ),
        ),
        Expanded(
          child: CoupleMilestonesView(
            milestones: ctrl.milestones,
            dayCount: ctrl.widgetSnapshot?.dayCount ?? 0,
            onCreateMilestone: ctrl.createMilestone,
            onTogglePinWidget: ctrl.toggleMilestonePin,
            onDeleteMilestone: ctrl.deleteMilestone,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveChat(BuildContext context, {bool compact = false}) {
    final ctrl = widget.controller;
    final chatChannel = _resolvedChatChannel();

    return ValueListenableBuilder<AppearancePreferences>(
      valueListenable: ctrl.appearance,
      builder: (context, prefs, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: ctrl.partnerTyping,
          builder: (context, typing, _) {
            return ChatView(
              channel: chatChannel,
              selfUser: ctrl.selfUser!,
              partnerUser: ctrl.partnerUser!,
              messages: ctrl.messagesFor(chatChannel.id),
              partnerTyping: typing,
              partnerLastReadId: ctrl.partnerLastReadFor(chatChannel.id),
              appearance: prefs,
              voiceRecorder: ctrl.platform.voiceRecorder,
              resolveMediaUrl: ctrl.api.resolveUrl,
              mediaHeaders: ctrl.api.authHeaders(),
              onSendText: (body, {replyToId}) => ctrl.sendTextMessage(
                chatChannel.id,
                body,
                replyToId: replyToId,
              ),
              onEditText: ctrl.editTextMessage,
              onSendPhoto: (file, {secondaryFile, caption = ''}) =>
                  ctrl.sendPhotoMessage(
                chatChannel.id,
                file,
                secondaryFile: secondaryFile,
                caption: caption,
              ),
              onSendVoiceNote: (rec, {replyToId}) => ctrl.sendVoiceNote(
                chatChannel.id,
                rec,
                replyToId: replyToId,
              ),
              onToggleReaction: ctrl.toggleMessageReaction,
              onTogglePin: ctrl.togglePinMessage,
              onDeleteMessage: (mid) => ctrl.deleteMessage(chatChannel.id, mid),
              onTypingChanged: (val) => ctrl.sendTyping(chatChannel.id, val),
              onSearchMessages: (q) =>
                  ctrl.searchChannelMessages(chatChannel.id, q),
              onLoadChannelMedia: () => ctrl.loadChannelMedia(chatChannel.id),
              onOpenLocket: () => _openLocketSheet(context),
              onJoinCallFromCard: () {
                setState(() {
                  _desktopSection = _DesktopSection.ruang;
                  _mobileTabIndex = 1;
                });
                unawaited(ctrl.joinRuangBerdua());
              },
              onSaveMediaToMemories: (msg) => ctrl.saveChatPhotoToMemories(msg),
              beRealCamera: ctrl.platform.beRealCamera,
              searchTrigger: compact ? _chatSearchTrigger : null,
              mediaGalleryTrigger: compact ? _chatMediaTrigger : null,
              compact: compact,
            );
          },
        );
      },
    );
  }

  Widget _buildWatchlist(BuildContext context) {
    final ctrl = widget.controller;
    return WatchlistView(
      items: ctrl.watchlist,
      onAddItem: ctrl.addWatchlistItem,
      onUpdateStatus: ctrl.updateWatchlistItem,
      onDeleteItem: ctrl.deleteWatchlistItem,
      onStartWatchSync: (item) async {
        setState(() {
          _desktopSection = _DesktopSection.ruang;
          _mobileTabIndex = 1;
        });
        if (!ctrl.rtc.state.value.inRoom) {
          await ctrl.joinRuangBerdua(callMode: 'nobar');
        }
        if (item.sourceKind == 'youtube' && item.sourceUrl.isNotEmpty) {
          await ctrl.watchSync.startYouTubeSession(
            item.sourceUrl,
            title: item.title,
          );
        }
      },
    );
  }

  Widget _buildMemories(BuildContext context) {
    final ctrl = widget.controller;
    return MemoriesView(
      moments: ctrl.memories,
      albums: ctrl.memoryAlbums,
      selectedAlbumId: ctrl.selectedAlbumId,
      sortOrder: ctrl.memorySort,
      locketHistory: ctrl.locketHistory,
      widgetSnapshot: ctrl.widgetSnapshot,
      resolveMediaUrl: ctrl.api.resolveUrl,
      mediaHeaders: ctrl.api.authHeaders(),
      onSelectAlbum: (albumId) => ctrl.setMemoryFilter(
        albumId: albumId,
        clearAlbum: albumId == null,
      ),
      onChangeSort: ctrl.setMemorySort,
      onCreateAlbum: ctrl.createMemoryAlbum,
      onDeleteAlbum: ctrl.deleteMemoryAlbum,
      onMoveToAlbum: ctrl.moveMemoryToAlbum,
      onAddMoment: (file, caption, {secondaryFile, albumId}) =>
          ctrl.addPermanentMemory(
        file,
        caption,
        secondaryFile: secondaryFile,
        albumId: albumId,
      ),
      onOpenLocket: () => _openLocketSheet(context),
      selfUserId: ctrl.selfUser?.id ?? 1,
      partnerName: ctrl.partnerUser?.displayName ?? 'Pasanganmu',
      onStreakNudge: ctrl.sendStreakNudge,
      beRealCamera: ctrl.platform.beRealCamera,
      onSendBeRealPrompt: ctrl.sendBeRealPrompt,
    );
  }

  Future<void> _openCreateChannelDialog(BuildContext context) async {
    final res = await showDialog<CreateChannelResult>(
      context: context,
      builder: (_) => const CreateChannelDialog(),
    );
    if (res != null) {
      await widget.controller.createCustomChannel(
        name: res.name,
        kind: res.kind,
        icon: res.icon,
      );
    }
  }

  Future<void> _openRenameChannelDialog(
    BuildContext context,
    Channel channel,
  ) async {
    final res = await showDialog<CreateChannelResult>(
      context: context,
      builder: (_) => CreateChannelDialog(
        initialName: channel.name,
        initialKind: channel.kind,
        initialIcon: channel.icon,
        isEditing: true,
      ),
    );
    if (res != null) {
      await widget.controller.renameChannel(
        channel.id,
        name: res.name,
        icon: res.icon,
      );
    }
  }

  Future<void> _openLocketSheet(BuildContext context) async {
    final ctrl = widget.controller;
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => LocketSendSheet(
        partnerName: ctrl.partnerUser?.displayName ?? 'pasanganmu',
        onSendLocket: ctrl.sendLocketPhoto,
        beRealCamera: ctrl.platform.beRealCamera,
        onSendBeRealPrompt: ctrl.sendBeRealPrompt,
      ),
    );
  }

  Future<void> _openUpdateSheet(BuildContext context) async {
    final ctrl = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => InAppUpdateSheet(
        progressListenable: ctrl.updateProgress,
        onStartUpdate: ctrl.startInAppUpdate,
        onOpenInstallSettings:
            ctrl.platform.updater.openAndroidInstallPermissionSettings,
      ),
    );
  }

  Future<void> _openAndroidSurvivalSheet(BuildContext context) async {
    final ctrl = widget.controller;
    final status = await ctrl.platform.callBridge.getAndroidSurvivalStatus();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => AndroidSurvivalSheet(
        status: status,
        onRequestNotifications: () =>
            ctrl.platform.callBridge.requestNotificationPermission(),
        onRequestBatteryExemption: () =>
            ctrl.platform.callBridge.requestIgnoreBatteryOptimizations(),
      ),
    );
  }

  Future<void> _openCustomizationStudio(BuildContext context) async {
    final ctrl = widget.controller;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (studioCtx) => CustomizationScreen(
          selfUser: ctrl.selfUser!,
          partnerUser: ctrl.partnerUser!,
          appVersionLabel: ctrl.appVersionLabel,
          preferences: ctrl.appearance.value,
          themeController: ctrl.themeController,
          techInspectorUnlocked: ctrl.techInspectorUnlocked.value,
          resolveMediaUrl: ctrl.api.resolveUrl,
          mediaHeaders: ctrl.api.authHeaders(),
          onUpdatePreferences: ctrl.updateAppearance,
          onUpdateStatus: ctrl.updateMyStatus,
          onUpdateMood: ctrl.updateMyMood,
          onUpdateAvatar: ctrl.updateMyAvatar,
          onPreviewChatSound: (preset) =>
              ctrl.platform.soundFx.previewChatSound(preset),
          onPreviewRingtone: (preset) =>
              ctrl.platform.soundFx.previewRingtone(preset),
          onPreviewKangen: () => ctrl.platform.soundFx.previewKangen(),
          onGeneratePairingCode: ctrl.generatePairingCode,
          onCheckForUpdate: () async {
            await ctrl.checkForUpdate(silent: false);
            if (studioCtx.mounted &&
                (ctrl.updateProgress.value.release?.updateAvailable ?? false)) {
              Navigator.of(studioCtx).pop();
              if (context.mounted) {
                await _openUpdateSheet(context);
              }
            }
          },
          onOpenAndroidSurvival: () => _openAndroidSurvivalSheet(context),
          onTechInspectorUnlockedChanged: ctrl.setTechInspectorUnlocked,
          onOpenTechInspector: () => ctrl.setTechInspectorOpen(true),
          onLogout: ctrl.logout,
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({
    required this.icon,
    required this.label,
    required this.collapsed,
    required this.selected,
    required this.onTap,
    this.accentColor,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final bool collapsed;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final fg = accentColor ?? (selected ? c.accentPrimary : c.textSecondary);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Tooltip(
        message: collapsed ? label : '',
        child: Material(
          color: selected ? c.accentSoft : Colors.transparent,
          borderRadius: s.radiusMd,
          child: InkWell(
            borderRadius: s.radiusMd,
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: s.minTouchTarget - 4),
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 0 : s.sm,
                vertical: s.xs,
              ),
              child: Row(
                mainAxisAlignment: collapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(icon, size: 19, color: fg),
                  if (!collapsed) ...[
                    SizedBox(width: s.sm),
                    Expanded(
                      child: Text(
                        label,
                        style: t.labelMd.copyWith(
                          color: selected ? c.textPrimary : fg,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (trailing != null) trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
