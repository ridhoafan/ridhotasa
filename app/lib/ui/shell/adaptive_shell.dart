import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/rtc/rtc.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../screens/auth_screen.dart';
import '../screens/chat_view.dart';
import '../screens/ruang_berdua_view.dart';
import '../screens/settings_sheet.dart';
import '../screens/spaces_view.dart';
import '../state/app_controller.dart';
import '../widgets/create_channel_dialog.dart';
import '../widgets/locket_send_sheet.dart';
import '../widgets/partner_presence_card.dart';
import '../widgets/tech_inspector_drawer.dart';
import '../widgets/updater_widgets.dart';

enum _DesktopSection { channel, checklist, ruang }

/// Responsive root shell for `ridhotasa` v1.1.0:
/// - `>= 1024dp`: Windows Desktop 2-pane cozy split + Cinema Mode + shortcuts
/// - `< 720dp`: Android Portrait 3-tab bottom nav (`Obrolan`, `Ruang`, `Bareng`)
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

  // Desktop navigation state
  _DesktopSection _desktopSection = _DesktopSection.channel;
  bool _railCollapsed = false;
  bool _desktopChatDrawerOpen = false;

  // Mobile navigation state (0 = Obrolan, 1 = Ruang, 2 = Bareng)
  int _mobileTabIndex = 0;
  int _barengSegment = 0; // 0 = Watchlist, 1 = Memori, 2 = Checklist

  @override
  void initState() {
    super.initState();
    _toastSub = widget.controller.toastStream.listen((msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    });
  }

  @override
  void dispose() {
    _toastSub?.cancel();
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
        return ValueListenableBuilder<bool>(
          valueListenable: ctrl.platform.pip.isInPipMode,
          builder: (context, inPip, _) {
            if (inPip) {
              return Scaffold(
                backgroundColor: context.colors.bgCanvas,
                body: RuangBerduaView(controller: ctrl),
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
                      child: Row(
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
                              child: _buildActiveChat(context, compact: true),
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
                  label: 'Checklist Bareng',
                  collapsed: _railCollapsed,
                  selected: _desktopSection == _DesktopSection.checklist,
                  onTap: () => setState(
                    () => _desktopSection = _DesktopSection.checklist,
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
                  onTap: () => _openSettings(context),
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
                      onTap: () => _openSettings(context),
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
                    tooltip: 'Pengaturan',
                    onPressed: () => _openSettings(context),
                    icon: const Icon(Icons.settings_outlined, size: 18),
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
        onAdd: ctrl.addChecklistItem,
        onToggle: ctrl.toggleChecklistItem,
        onDelete: ctrl.deleteChecklistItem,
      );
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
  // ANDROID MOBILE LAYOUT (Portrait 3-Tab + Landscape Auto-Cinema / Split-Frame)
  // ===========================================================================

  Widget _buildMobileLayout(BuildContext context, {required bool isLandscape}) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final self = ctrl.selfUser!;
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
      mobileBody = Scaffold(
        backgroundColor: c.bgCanvas,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(62),
          child: Container(
            decoration: BoxDecoration(
              color: c.bgRail,
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: s.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: PartnerTopPill(
                        partner: partner,
                        inVoiceRoom: ctrl.rtc.state.value.partnerInRoom ||
                            (ctrl.widgetSnapshot?.inVoiceRoom ?? false),
                        resolveMediaUrl: ctrl.api.resolveUrl,
                        mediaHeaders: ctrl.api.authHeaders(),
                        onSendKangen: ctrl.sendKangen,
                        onTapPartner: () => setState(() => _mobileTabIndex = 1),
                      ),
                    ),
                    SizedBox(width: s.xs),
                    Semantics(
                      button: true,
                      label: 'Buka pengaturan dan profil',
                      child: InkWell(
                        borderRadius: s.radiusPill,
                        onTap: () => _openSettings(context),
                        child: Padding(
                          padding: EdgeInsets.all(s.xxs),
                          child: MascotAvatarBadge(
                            character: mascotForUserSlot(self.id),
                            mood: mascotMoodFromPreset(self.statusPreset),
                            size: 36,
                            showPresenceDot: false,
                          ),
                        ),
                      ),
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
                  _buildMobileChatTab(context),
                  RuangBerduaView(
                    controller: ctrl,
                    onToggleChatDrawer: () =>
                        _openMobileInCallChatSheet(context),
                  ),
                  _buildMobileBarengTab(context),
                ],
              ),
            ),

            ValueListenableBuilder<RtcCallState>(
              valueListenable: ctrl.rtc.state,
              builder: (context, call, _) {
                if (!call.inRoom || _mobileTabIndex == 1) {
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
                                    AppCopy.roomTitle,
                                    style: t.labelSm.copyWith(
                                      color: c.textPrimary,
                                    ),
                                  ),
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
                            IconButton(
                              tooltip:
                                  call.muted ? 'Nyalakan mic' : 'Bisukan mic',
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
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: c.bgRail,
            border: Border(top: BorderSide(color: c.borderHairline)),
          ),
          child: NavigationBar(
            height: 64,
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
                icon: const Icon(Icons.photo_library_outlined),
                selectedIcon: Icon(
                  Icons.photo_library_rounded,
                  color: c.accentPrimary,
                ),
                label: 'Bareng',
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        mobileBody,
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

  Widget _buildMobileChatTab(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final chatChannels = ctrl.channels
        .where((ch) => ch.kind == 'chat')
        .toList(growable: false);

    return Column(
      children: [
        Container(
          height: 52,
          decoration: BoxDecoration(
            color: c.bgCanvas,
            border: Border(bottom: BorderSide(color: c.borderHairline)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xxs),
            children: [
              ...chatChannels.map((ch) {
                final selected = ctrl.activeChannelId == ch.id;
                return Padding(
                  padding: EdgeInsets.only(right: s.xs),
                  child: Semantics(
                    button: true,
                    selected: selected,
                    label: 'Ruang ${ch.name}',
                    hint: ch.isSystem
                        ? null
                        : 'Tahan untuk ubah nama atau hapus ruang',
                    child: InkWell(
                      borderRadius: s.radiusPill,
                      onTap: () => ctrl.selectChannel(ch.id),
                      onLongPress: ch.isSystem
                          ? null
                          : () => _openMobileChannelActions(context, ch),
                      child: Container(
                        constraints: BoxConstraints(
                          minHeight: s.minTouchTarget - 4,
                        ),
                        padding: EdgeInsets.symmetric(horizontal: s.sm),
                        decoration: BoxDecoration(
                          color: selected ? c.accentSoft : c.bgSurface,
                          borderRadius: s.radiusPill,
                          border: Border.all(
                            color: selected ? c.accentPrimary : c.borderHairline,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              iconDataForChannel(ch.icon, ch.kind),
                              size: 16,
                              color: selected ? c.accentPrimary : c.textSecondary,
                            ),
                            SizedBox(width: s.xxs + 2),
                            Text(
                              '# ${ch.name}',
                              style: t.labelSm.copyWith(
                                color: selected ? c.accentPrimary : c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
              Semantics(
                button: true,
                label: AppCopy.createSpaceTitle,
                child: InkWell(
                  borderRadius: s.radiusPill,
                  onTap: () => _openCreateChannelDialog(context),
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: s.minTouchTarget - 4,
                    ),
                    padding: EdgeInsets.symmetric(horizontal: s.sm),
                    decoration: BoxDecoration(
                      color: c.bgSurface,
                      borderRadius: s.radiusPill,
                      border: Border.all(color: c.borderHairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: c.accentPrimary,
                        ),
                        SizedBox(width: s.xxs),
                        Text(
                          'Ruang Baru',
                          style: t.labelSm.copyWith(color: c.accentPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _buildActiveChat(context, compact: true)),
      ],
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

  Widget _buildMobileBarengTab(BuildContext context) {
    final s = context.space;
    final ctrl = widget.controller;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.xs),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Watchlist')),
              ButtonSegment(value: 1, label: Text('Memori')),
              ButtonSegment(value: 2, label: Text('Checklist')),
            ],
            selected: <int>{_barengSegment},
            onSelectionChanged: (sel) =>
                setState(() => _barengSegment = sel.first),
          ),
        ),
        Expanded(
          child: switch (_barengSegment) {
            0 => _buildWatchlist(context),
            1 => _buildMemories(context),
            _ => ChecklistView(
                items: ctrl.checklist,
                onAdd: ctrl.addChecklistItem,
                onToggle: ctrl.toggleChecklistItem,
                onDelete: ctrl.deleteChecklistItem,
              ),
          },
        ),
      ],
    );
  }

  // ===========================================================================
  // SHARED VIEWS & MODAL LAUNCHERS
  // ===========================================================================

  Widget _buildActiveChat(BuildContext context, {bool compact = false}) {
    final ctrl = widget.controller;
    final chatChannel =
        ctrl.activeChannel != null && ctrl.activeChannel!.kind == 'chat'
            ? ctrl.activeChannel!
            : ctrl.channels.firstWhere(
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

    return ValueListenableBuilder<bool>(
      valueListenable: ctrl.partnerTyping,
      builder: (context, typing, _) {
        return ChatView(
          channel: chatChannel,
          selfUser: ctrl.selfUser!,
          partnerUser: ctrl.partnerUser!,
          messages: ctrl.messagesFor(chatChannel.id),
          partnerTyping: typing,
          resolveMediaUrl: ctrl.api.resolveUrl,
          mediaHeaders: ctrl.api.authHeaders(),
          onSendText: (body, {replyToId}) =>
              ctrl.sendTextMessage(chatChannel.id, body, replyToId: replyToId),
          onSendPhoto: (file, {caption = ''}) =>
              ctrl.sendPhotoMessage(chatChannel.id, file, caption: caption),
          onToggleReaction: ctrl.toggleMessageReaction,
          onTogglePin: ctrl.togglePinMessage,
          onDeleteMessage: (mid) => ctrl.deleteMessage(chatChannel.id, mid),
          onTypingChanged: (val) => ctrl.sendTyping(chatChannel.id, val),
          onOpenLocket: () => _openLocketSheet(context),
          onJoinCallFromCard: () {
            setState(() {
              _desktopSection = _DesktopSection.ruang;
              _mobileTabIndex = 1;
            });
            unawaited(ctrl.joinRuangBerdua());
          },
          onSaveMediaToMemories: (msg) => ctrl.saveChatPhotoToMemories(msg),
          compact: compact,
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
      onAddMoment: (file, caption, {albumId}) =>
          ctrl.addPermanentMemory(file, caption, albumId: albumId),
      onOpenLocket: () => _openLocketSheet(context),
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

  Future<void> _openSettings(BuildContext context) async {
    final ctrl = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SettingsSheet(
        selfUser: ctrl.selfUser!,
        appVersionLabel: ctrl.appVersionLabel,
        themeController: ctrl.themeController,
        techInspectorUnlocked: ctrl.techInspectorUnlocked.value,
        resolveMediaUrl: ctrl.api.resolveUrl,
        mediaHeaders: ctrl.api.authHeaders(),
        onUpdateStatus: ctrl.updateMyStatus,
        onUpdateAvatar: ctrl.updateMyAvatar,
        onGeneratePairingCode: ctrl.generatePairingCode,
        onCheckForUpdate: () async {
          await ctrl.checkForUpdate(silent: false);
          if (context.mounted &&
              (ctrl.updateProgress.value.release?.updateAvailable ?? false)) {
            Navigator.of(context).pop();
            await _openUpdateSheet(context);
          }
        },
        onOpenAndroidSurvival: () => _openAndroidSurvivalSheet(context),
        onTechInspectorUnlockedChanged: ctrl.setTechInspectorUnlocked,
        onOpenTechInspector: () => ctrl.setTechInspectorOpen(true),
        onLogout: ctrl.logout,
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
