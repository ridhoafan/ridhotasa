import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/models/models.dart';
import '../../core/rtc/rtc.dart';
import '../../core/sync/sync.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../state/app_controller.dart';
import '../widgets/draggable_pip_overlay.dart';
import '../widgets/dual_audio_mixer_sheet.dart';

String formatCallDuration(int totalSeconds) {
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) {
    return '${h.toString().padLeft(2, '0')}:$mm:$ss';
  }
  return '$mm:$ss';
}

/// **Ruang Berdua** (v1.1.0) — Voice, Video, 1080p60 Screen Share, Discord-Style
/// Nobar Split-Frame (0% movie obstruction!), Solo Self-Camera with dynamic
/// orientation-matched aspect ratio, Android System PiP full-bleed mode,
/// OLED Sleep Video Call, File Lokal Ready-Check Lobby, and In-Call Chat!
///
/// 60/120fps Performance Rules strictly enforced:
/// - ZERO `BackdropFilter` / `ImageFilter.blur` over video streams
/// - Every `RTCVideoView`, `Video`, and `InAppWebView` wrapped in `RepaintBoundary`
/// - Timers, VU meters & unread badges isolated in leaf `ValueListenableBuilder`s
class RuangBerduaView extends StatefulWidget {
  const RuangBerduaView({
    super.key,
    required this.controller,
    this.isLandscapeCinema = false,
    this.forceSystemPip = false,
    this.onToggleChatDrawer,
  });

  final AppController controller;
  final bool isLandscapeCinema;
  final bool forceSystemPip;
  final VoidCallback? onToggleChatDrawer;

  @override
  State<RuangBerduaView> createState() => _RuangBerduaViewState();
}

class _RuangBerduaViewState extends State<RuangBerduaView> {
  bool _hudVisible = true;
  bool _cameraStripVisible = true;
  Timer? _hudHideTimer;

  LocalFilePlayerAdapter? _localAdapter;
  YouTubePlayerAdapter? _ytAdapter;
  String? _ytLoopbackUrl;
  String? _loadedMediaId;

  @override
  void initState() {
    super.initState();
    widget.controller.watchSync.state.addListener(_onSyncStateChanged);
    widget.controller.rtc.state.addListener(_onRtcVideoHudCheck);
  }

  @override
  void dispose() {
    _hudHideTimer?.cancel();
    widget.controller.watchSync.state.removeListener(_onSyncStateChanged);
    widget.controller.rtc.state.removeListener(_onRtcVideoHudCheck);
    _disposeSyncAdapters();
    super.dispose();
  }

  bool _wasRemoteCamActive = false;

  void _onRtcVideoHudCheck() {
    final call = widget.controller.rtc.state.value;
    final remoteCam = call.inRoom && call.remoteCameraActive && !call.sleepMode;
    if (remoteCam && !_wasRemoteCamActive) {
      // Auto-hide floating controls after 4s once partner video starts (WhatsApp style)
      _scheduleHudAutoHide();
    } else if (!remoteCam && _wasRemoteCamActive) {
      _hudHideTimer?.cancel();
      widget.controller.videoHudVisible.value = true;
      if (!_hudVisible && mounted) {
        setState(() => _hudVisible = true);
      }
    }
    _wasRemoteCamActive = remoteCam;
  }

  void _scheduleHudAutoHide() {
    _hudHideTimer?.cancel();
    _hudHideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      final call = widget.controller.rtc.state.value;
      final shouldHide = widget.isLandscapeCinema ||
          widget.controller.cinemaMode.value ||
          (call.inRoom && call.remoteCameraActive && !call.sleepMode);
      if (shouldHide) {
        setState(() => _hudVisible = false);
        widget.controller.videoHudVisible.value = false;
      }
    });
  }

  void _disposeSyncAdapters() {
    widget.controller.watchSync.attachAdapter(null);
    unawaited(_localAdapter?.dispose());
    _localAdapter = null;
    unawaited(_ytAdapter?.dispose());
    _ytAdapter = null;
    _ytLoopbackUrl = null;
    _loadedMediaId = null;
  }

  void _onSyncStateChanged() {
    final syncState = widget.controller.watchSync.state.value;
    final remote = syncState.remoteState;
    if (!remote.active) {
      if (_localAdapter != null || _ytAdapter != null) {
        _disposeSyncAdapters();
        if (mounted) setState(() {});
      }
      return;
    }

    if (remote.isYouTube && _loadedMediaId != remote.mediaId) {
      _loadedMediaId = remote.mediaId;
      unawaited(_activateYouTubePlayer(remote.mediaId));
    } else if (remote.isLocalFile &&
        syncState.localFilePath != null &&
        _loadedMediaId != syncState.localFilePath) {
      _loadedMediaId = syncState.localFilePath;
      unawaited(_activateLocalPlayer(syncState.localFilePath!));
    }
  }

  Future<void> _activateYouTubePlayer(String videoId) async {
    await _localAdapter?.dispose();
    _localAdapter = null;
    _ytAdapter ??= YouTubePlayerAdapter();
    widget.controller.watchSync.attachAdapter(_ytAdapter);
    final url = await _ytAdapter!.startLoopbackHost(videoId: videoId);
    if (mounted) {
      setState(() => _ytLoopbackUrl = url);
    }
    await widget.controller.watchSync.markReady();
  }

  Future<void> _activateLocalPlayer(String filePath) async {
    await _ytAdapter?.dispose();
    _ytAdapter = null;
    _ytLoopbackUrl = null;
    if (_localAdapter == null) {
      LocalFilePlayerAdapter.ensureMediaKitInitialized();
      _localAdapter = LocalFilePlayerAdapter();
    }
    widget.controller.watchSync.attachAdapter(_localAdapter);
    await _localAdapter!.openLocalFile(filePath, autoPlay: false);
    if (mounted) setState(() {});
    await widget.controller.watchSync.markReady();
  }

  void _pokeHud() {
    final next = !_hudVisible;
    setState(() => _hudVisible = next);
    widget.controller.videoHudVisible.value = next;
    _hudHideTimer?.cancel();
    if (next) {
      _scheduleHudAutoHide();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    // Android System Picture-in-Picture: render 100% full-bleed video with ZERO HUD!
    return ValueListenableBuilder<bool>(
      valueListenable: ctrl.platform.pip.isInPipMode,
      builder: (context, inPip, _) {
        return ValueListenableBuilder<RtcCallState>(
          valueListenable: ctrl.rtc.state,
          builder: (context, call, _) {
            if (inPip || widget.forceSystemPip) {
              return _buildSystemPipView(context, call);
            }
            if (!call.inRoom) {
              return _IdleRoomView(controller: ctrl, call: call);
            }
            if (call.sleepMode) {
              return _SleepModeView(controller: ctrl, call: call);
            }
            return _buildActiveStage(context, call);
          },
        );
      },
    );
  }

  /// 100% full-bleed partner-only miniplayer view when Android enters System PiP mode.
  Widget _buildSystemPipView(BuildContext context, RtcCallState call) {
    final ctrl = widget.controller;
    final c = context.colors;
    final t = context.text;
    final partnerName = ctrl.partnerUser?.displayName ?? 'Pasangan';

    if (call.remoteScreenActive) {
      return ColoredBox(
        color: c.bgCanvas,
        child: RepaintBoundary(
          child: RTCVideoView(
            ctrl.rtc.remoteScreenRenderer,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
          ),
        ),
      );
    }
    if (call.remoteCameraActive) {
      return ColoredBox(
        color: c.bgCanvas,
        child: RepaintBoundary(
          child: RTCVideoView(
            ctrl.rtc.remoteCameraRenderer,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
        ),
      );
    }
    return ColoredBox(
      color: c.bgCanvas,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MascotAvatarBadge(
                character: mascotForUserSlot(ctrl.partnerUser?.id ?? 2),
                mood: call.partnerInRoom
                    ? MascotMood.online
                    : MascotMood.offline,
                size: 48,
                showPresenceDot: false,
              ),
              const SizedBox(height: 6),
              Text(
                call.partnerInRoom
                    ? 'Kamera $partnerName mati'
                    : 'Menunggu $partnerName...',
                style: t.overline.copyWith(color: c.textSecondary),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveStage(BuildContext context, RtcCallState call) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final partnerName = ctrl.partnerUser?.displayName ?? 'Pasanganmu';

    return ValueListenableBuilder<WatchSyncUiState>(
      valueListenable: ctrl.watchSync.state,
      builder: (context, syncUi, _) {
        final hasWatchSync = syncUi.isActive;
        final hasScreen = call.remoteScreenActive || call.screenOn;
        final hasPrimaryMedia = hasWatchSync || hasScreen;

        // Discord-style Split-Frame layout whenever Watch-Sync or Screen Share is active
        if (hasPrimaryMedia) {
          return _buildNobarSplitStage(
            context,
            call: call,
            syncUi: syncUi,
            partnerName: partnerName,
            hasWatchSync: hasWatchSync,
          );
        }

        // Standard Voice / Video Duo Stage (WhatsApp-style tap-to-toggle full video!)
        final isPartnerVideo = call.remoteCameraActive;
        final showDuoHud = !isPartnerVideo || _hudVisible;

        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: isPartnerVideo ? _pokeHud : null,
              child: ColoredBox(
                color: c.bgCanvas,
                child: _buildVoiceOrVideoDuoStage(
                  context,
                  call,
                  partnerName,
                  hudVisible: showDuoHud,
                ),
              ),
            ),

            // Isolated Floating Reactions Overlay (RepaintBoundary)
            FloatingReactionOverlay(reactionStream: ctrl.reactionStream),

            // Top bar (auto-hides cleanly on video calls; tap video to toggle!)
            AnimatedOpacity(
              opacity: showDuoHud ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: IgnorePointer(
                ignoring: !showDuoHud,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [c.videoScrim, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.md,
                          vertical: s.xs,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                _LiveRoomStatusChip(
                                  label: AppCopy.roomTitle,
                                  connected: call.phase ==
                                      RtcConnectionPhase.connected,
                                  durationListenable: ctrl.callDurationSeconds,
                                ),
                                const Spacer(),
                                _InspectorTriggerButton(controller: ctrl),
                                if (widget.onToggleChatDrawer != null)
                                  _InCallChatIconButton(
                                    unreadListenable:
                                        ctrl.unreadInCallChatCount,
                                    onTap: widget.onToggleChatDrawer!,
                                  ),
                              ],
                            ),
                            if (call.muted)
                              Padding(
                                padding: EdgeInsets.only(top: s.xs),
                                child: Text(
                                  AppCopy.micMutedReminder,
                                  style: t.bodySm.copyWith(color: c.statusWarn),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Tactile Controls Pill (slides & fades out when HUD hidden!)
            AnimatedSlide(
              offset: showDuoHud ? Offset.zero : const Offset(0, 0.35),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: showDuoHud ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !showDuoHud,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.sm),
                        child: _buildControlPill(
                          context,
                          call: call,
                          partnerName: partnerName,
                          hasPrimaryMedia: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Discord-style Nobar Split-Frame:
  /// - **Mobile Portrait**: 16:9 movie cleanly on TOP (0% covered!) + 2 side-by-side
  ///   partner & self camera boxes BELOW + Watch-Sync/Reactions + compact controls!
  /// - **Landscape / Desktop**: Movie cleanly on LEFT (~78%) + collapsible vertical
  ///   camera strip on RIGHT!
  Widget _buildNobarSplitStage(
    BuildContext context, {
    required RtcCallState call,
    required WatchSyncUiState syncUi,
    required String partnerName,
    required bool hasWatchSync,
  }) {
    final c = context.colors;
    final s = context.space;
    final ctrl = widget.controller;
    final selfName = ctrl.selfUser?.displayName ?? 'Kamu';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide =
            constraints.maxWidth >= 720 || widget.isLandscapeCinema;
        final movieViewport = hasWatchSync
            ? _buildWatchSyncViewport(context, syncUi, partnerName)
            : _buildScreenShareViewport(call);

        if (!isWide) {
          // MOBILE PORTRAIT SPLIT-FRAME (0% movie obstruction!)
          return ColoredBox(
            color: c.bgCanvas,
            child: SafeArea(
              child: Column(
                children: [
                  // Compact top header above movie
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: s.sm,
                      vertical: s.xxs,
                    ),
                    child: Row(
                      children: [
                        _LiveRoomStatusChip(
                          label: hasWatchSync ? 'Nobar Sync' : 'Share Layar',
                          connected: call.phase == RtcConnectionPhase.connected,
                          durationListenable: ctrl.callDurationSeconds,
                        ),
                        const Spacer(),
                        _InspectorTriggerButton(controller: ctrl),
                        if (widget.onToggleChatDrawer != null)
                          _InCallChatIconButton(
                            unreadListenable: ctrl.unreadInCallChatCount,
                            onTap: widget.onToggleChatDrawer!,
                          ),
                      ],
                    ),
                  ),

                  // 1. Clean 16:9 Movie Viewport (ZERO overlays covering subtitles!)
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: c.bgRail, child: movieViewport),
                        FloatingReactionOverlay(
                          reactionStream: ctrl.reactionStream,
                        ),
                      ],
                    ),
                  ),

                  // TURN relay advisory banner (if active during screen share)
                  _TurnRelayBanner(
                    controller: ctrl,
                    hasWatchSync: hasWatchSync,
                    onSwitchToSync: () => _openNobarPicker(context),
                  ),

                  // Watch-Sync transport bar
                  if (hasWatchSync)
                    Padding(
                      padding: EdgeInsets.fromLTRB(s.sm, s.xs, s.sm, 0),
                      child: _WatchSyncBar(
                        syncUi: syncUi,
                        partnerName: partnerName,
                        engine: ctrl.watchSync,
                        onPickMatchingLocalFile: () =>
                            _pickLocalFileForSync(isJoining: true),
                      ),
                    ),

                  // 2. Side-by-side Partner & Self Camera Boxes below movie
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(s.sm),
                      child: Row(
                        children: [
                          Expanded(
                            child: _SplitCameraTile(
                              label: partnerName,
                              isPartner: true,
                              hasVideo: call.remoteCameraActive,
                              renderer: ctrl.rtc.remoteCameraRenderer,
                              userId: ctrl.partnerUser?.id ?? 2,
                              audioLevelListenable: _MappedLevelListenable(
                                ctrl.audioMixer.audioLevels,
                                (snap) => snap.partnerVoiceLevel,
                              ),
                            ),
                          ),
                          SizedBox(width: s.xs),
                          Expanded(
                            child: _SplitCameraTile(
                              label: selfName,
                              isPartner: false,
                              hasVideo: call.camOn,
                              mirror: call.isFrontCamera,
                              renderer: ctrl.rtc.localCameraRenderer,
                              userId: ctrl.selfUser?.id ?? 1,
                              audioLevelListenable: _MappedLevelListenable(
                                ctrl.audioMixer.audioLevels,
                                (snap) => snap.localMicLevel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Quick Reactions strip
                  _QuickReactionsBar(onReact: ctrl.sendNobarReaction),
                  SizedBox(height: s.xs),

                  // Compact bottom call controls
                  Padding(
                    padding: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.xs),
                    child: _buildControlPill(
                      context,
                      call: call,
                      partnerName: partnerName,
                      hasPrimaryMedia: true,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // LANDSCAPE / DESKTOP SPLIT-FRAME: Movie LEFT (~78%) + Collapsible Camera Strip RIGHT
        final stripWidth = constraints.maxWidth >= 1024 ? 216.0 : 156.0;
        final showHud = _hudVisible;

        return ColoredBox(
          color: c.bgCanvas,
          child: Row(
            children: [
              // Left: Clean Movie Stage with tap-to-toggle auto-hiding HUD
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _pokeHud,
                      child: movieViewport,
                    ),
                    FloatingReactionOverlay(
                      reactionStream: ctrl.reactionStream,
                    ),

                    // Top auto-hiding HUD
                    AnimatedOpacity(
                      opacity: showHud ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !showHud,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [c.videoScrim, Colors.transparent],
                              ),
                            ),
                            child: SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.md,
                                  vertical: s.xs,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        _LiveRoomStatusChip(
                                          label: hasWatchSync
                                              ? 'Nobar Sync'
                                              : 'Share Layar',
                                          connected: call.phase ==
                                              RtcConnectionPhase.connected,
                                          durationListenable:
                                              ctrl.callDurationSeconds,
                                        ),
                                        const Spacer(),
                                        _InspectorTriggerButton(
                                          controller: ctrl,
                                        ),
                                        if (widget.onToggleChatDrawer != null)
                                          _InCallChatIconButton(
                                            unreadListenable:
                                                ctrl.unreadInCallChatCount,
                                            onTap: widget.onToggleChatDrawer!,
                                          ),
                                        IconButton(
                                          tooltip: _cameraStripVisible
                                              ? 'Sembunyikan kamera samping'
                                              : 'Tampilkan kamera samping',
                                          onPressed: () => setState(
                                            () => _cameraStripVisible =
                                                !_cameraStripVisible,
                                          ),
                                          icon: Icon(
                                            _cameraStripVisible
                                                ? Icons.view_sidebar_rounded
                                                : Icons.view_sidebar_outlined,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        if (!widget.isLandscapeCinema)
                                          ValueListenableBuilder<bool>(
                                            valueListenable: ctrl.cinemaMode,
                                            builder: (_, isCinema, __) =>
                                                IconButton(
                                              tooltip: isCinema
                                                  ? 'Keluar Mode Bioskop (F)'
                                                  : 'Mode Bioskop Penuh (F)',
                                              onPressed: () =>
                                                  ctrl.cinemaMode.value =
                                                      !isCinema,
                                              icon: Icon(
                                                isCinema
                                                    ? Icons
                                                        .fullscreen_exit_rounded
                                                    : Icons.fullscreen_rounded,
                                                color: c.textPrimary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    _TurnRelayBanner(
                                      controller: ctrl,
                                      hasWatchSync: hasWatchSync,
                                      onSwitchToSync: () =>
                                          _openNobarPicker(context),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Bottom auto-hiding HUD
                    AnimatedOpacity(
                      opacity: showHud ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !showHud,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [c.videoScrim, Colors.transparent],
                              ),
                            ),
                            child: SafeArea(
                              top: false,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  s.md,
                                  s.md,
                                  s.md,
                                  s.sm,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (hasWatchSync)
                                      _WatchSyncBar(
                                        syncUi: syncUi,
                                        partnerName: partnerName,
                                        engine: ctrl.watchSync,
                                        onPickMatchingLocalFile: () =>
                                            _pickLocalFileForSync(
                                          isJoining: true,
                                        ),
                                      ),
                                    SizedBox(height: s.xs),
                                    _QuickReactionsBar(
                                      onReact: ctrl.sendNobarReaction,
                                    ),
                                    SizedBox(height: s.xs),
                                    _buildControlPill(
                                      context,
                                      call: call,
                                      partnerName: partnerName,
                                      hasPrimaryMedia: true,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Right: Collapsible Vertical Camera Strip (Partner top, Self bottom)
              if (_cameraStripVisible)
                Container(
                  width: stripWidth,
                  padding: EdgeInsets.all(s.xs),
                  decoration: BoxDecoration(
                    color: c.bgRail,
                    border: Border(left: BorderSide(color: c.borderHairline)),
                  ),
                  child: SafeArea(
                    left: false,
                    child: Column(
                      children: [
                        Expanded(
                          child: _SplitCameraTile(
                            label: partnerName,
                            isPartner: true,
                            hasVideo: call.remoteCameraActive,
                            renderer: ctrl.rtc.remoteCameraRenderer,
                            userId: ctrl.partnerUser?.id ?? 2,
                            audioLevelListenable: _MappedLevelListenable(
                              ctrl.audioMixer.audioLevels,
                              (snap) => snap.partnerVoiceLevel,
                            ),
                          ),
                        ),
                        SizedBox(height: s.xs),
                        Expanded(
                          child: _SplitCameraTile(
                            label: selfName,
                            isPartner: false,
                            hasVideo: call.camOn,
                            mirror: true,
                            renderer: ctrl.rtc.localCameraRenderer,
                            userId: ctrl.selfUser?.id ?? 1,
                            audioLevelListenable: _MappedLevelListenable(
                              ctrl.audioMixer.audioLevels,
                              (snap) => snap.localMicLevel,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlPill(
    BuildContext context, {
    required RtcCallState call,
    required String partnerName,
    required bool hasPrimaryMedia,
  }) {
    final c = context.colors;
    final s = context.space;
    final ctrl = widget.controller;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
        decoration: BoxDecoration(
          color: c.bgSurface,
          borderRadius: s.radiusPill,
          border: Border.all(color: c.borderHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CallControlBtn(
              icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
              tooltip: call.muted
                  ? 'Nyalakan mikrofon (M)'
                  : 'Bisukan mikrofon (M)',
              active: call.muted,
              activeColor: c.statusDanger,
              onTap: () => ctrl.toggleMuteWithFx(),
            ),
            SizedBox(width: s.xs),
            _CallControlBtn(
              icon: call.camOn
                  ? Icons.videocam_rounded
                  : Icons.videocam_off_outlined,
              tooltip: call.camOn ? 'Matikan kamera' : 'Nyalakan kamera',
              active: call.camOn,
              activeColor: c.accentPrimary,
              onTap: () {
                HapticFeedback.selectionClick();
                ctrl.rtc.toggleCamera();
              },
            ),
            if (call.camOn) ...[
              SizedBox(width: s.xs),
              _CallControlBtn(
                icon: Icons.cameraswitch_rounded,
                tooltip: call.isFrontCamera
                    ? 'Pindah ke kamera belakang'
                    : 'Pindah ke kamera depan',
                active: !call.isFrontCamera,
                activeColor: c.accentPartner,
                onTap: ctrl.switchCamera,
              ),
            ],
            SizedBox(width: s.xs),
            _CallControlBtn(
              icon: Icons.live_tv_rounded,
              tooltip: 'Mulai Nobar atau Share Layar',
              active: hasPrimaryMedia,
              activeColor: c.accentPrimary,
              onTap: () => _openNobarPicker(context),
            ),
            SizedBox(width: s.xs),
            _CallControlBtn(
              icon: Icons.tune_rounded,
              tooltip: 'Mixer Suara dan Auto-Ducking',
              onTap: () => _openAudioMixer(context, partnerName),
            ),
            SizedBox(width: s.xs),
            _CallControlBtn(
              icon: Icons.nightlight_round,
              tooltip: AppCopy.sleepModeLabel,
              active: call.sleepMode,
              activeColor: c.statusSleep,
              onTap: () => ctrl.toggleSleepMode(true),
            ),
            SizedBox(width: s.sm),
            _CallControlBtn(
              icon: Icons.call_end_rounded,
              tooltip: 'Keluar Ruang Berdua',
              active: true,
              activeColor: c.statusDanger,
              onTap: ctrl.leaveRuangBerdua,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWatchSyncViewport(
    BuildContext context,
    WatchSyncUiState syncUi,
    String partnerName,
  ) {
    final remote = syncUi.remoteState;
    if (remote.isYouTube && _ytLoopbackUrl != null && _ytAdapter != null) {
      return RepaintBoundary(
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(_ytLoopbackUrl!)),
          initialSettings: InAppWebViewSettings(
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            transparentBackground: true,
          ),
          onWebViewCreated: (webCtrl) {
            _ytAdapter!.attachWebViewController(webCtrl);
          },
        ),
      );
    }

    if (remote.isLocalFile && _localAdapter != null) {
      return RepaintBoundary(
        child: Video(
          controller: _localAdapter!.videoController,
          controls: NoVideoControls,
        ),
      );
    }

    // File Lokal Sync Lobby with 2-person Ready Check & File Match Status
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final selfId = widget.controller.selfUser?.id ?? 1;
    final partnerId = widget.controller.partnerUser?.id ?? 2;
    final selfReady = remote.readyUserIds.contains(selfId);
    final partnerReady = remote.readyUserIds.contains(partnerId);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(s.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                remote.title.isNotEmpty ? remote.title : 'Lobby Nobar File Lokal',
                style: t.titleMd,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: s.xs),
              Text(
                remote.isLocalFile
                    ? AppCopy.localFilePrompt(
                        partnerName,
                        remote.fileMeta?.name ?? remote.mediaId,
                      )
                    : AppCopy.waitingPartnerReady(partnerName),
                style: t.bodySm,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: s.md),

              // 2-person Ready Check badges
              Wrap(
                alignment: WrapAlignment.center,
                spacing: s.xs,
                runSpacing: s.xs,
                children: [
                  _ReadyBadge(
                    label: 'Kamu: ${selfReady ? "Siap" : "Belum siap"}',
                    ready: selfReady,
                  ),
                  _ReadyBadge(
                    label:
                        '$partnerName: ${partnerReady ? "Siap" : "Menunggu"}',
                    ready: partnerReady,
                  ),
                ],
              ),

              if (syncUi.fileMatchStatus != FileMatchStatus.none) ...[
                SizedBox(height: s.xs),
                Text(
                  switch (syncUi.fileMatchStatus) {
                    FileMatchStatus.exact => 'File cocok 100% dan siap sinkron.',
                    FileMatchStatus.durationOnlyWarning =>
                      'Durasi file sama, tetap bisa ditonton bareng.',
                    FileMatchStatus.mismatch =>
                      'File sedikit berbeda durasinya. Tetap lanjut atau pindah ke Share Layar.',
                    FileMatchStatus.none => '',
                  },
                  style: t.bodySm.copyWith(
                    color: syncUi.fileMatchStatus == FileMatchStatus.mismatch
                        ? c.statusWarn
                        : c.statusOnline,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],

              SizedBox(height: s.md),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: s.xs,
                runSpacing: s.xs,
                children: [
                  if (remote.isLocalFile)
                    FilledButton.icon(
                      onPressed: () => _pickLocalFileForSync(isJoining: true),
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Pilih File Lokal'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () {
                      widget.controller.watchSync.closeSession();
                      unawaited(_startScreenShareFlow(context));
                    },
                    icon: const Icon(Icons.screen_share_outlined, size: 18),
                    label: const Text('Pindah ke Share Layar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScreenShareViewport(RtcCallState call) {
    final renderer = call.remoteScreenActive
        ? widget.controller.rtc.remoteScreenRenderer
        : widget.controller.rtc.localScreenRenderer;
    return RepaintBoundary(
      child: RTCVideoView(
        renderer,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      ),
    );
  }

  Widget _buildVoiceOrVideoDuoStage(
    BuildContext context,
    RtcCallState call,
    String partnerName, {
    bool hudVisible = true,
  }) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final selfRatio = call.localVideoAspectRatio.clamp(0.45, 2.2);

    // Case 1: Partner camera active -> full partner cam + orientation-matched Draggable PiP for self
    if (call.remoteCameraActive) {
      final pipWidth = selfRatio < 1.0 ? 104.0 : 168.0;
      final pipHeight = (pipWidth / selfRatio).clamp(88.0, 184.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: RTCVideoView(
              ctrl.rtc.remoteCameraRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          ),
          if (call.camOn)
            DraggablePipOverlay(
              width: pipWidth,
              height: pipHeight,
              subtitleSafeBottom: hudVisible ? s.pipSubtitleSafeBottom : 20.0,
              child: RepaintBoundary(
                child: RTCVideoView(
                  ctrl.rtc.localCameraRenderer,
                  mirror: call.isFrontCamera,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ),
        ],
      );
    }

    // Case 2 (v1.1.0 P0 FIX): Solo self-camera preview visible immediately with
    // dynamic orientation-matched aspect ratio (slender portrait on mobile, NOT square!)
    if (call.camOn) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(s.lg, 72, s.lg, 96),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: selfRatio,
                    child: ClipRRect(
                      borderRadius: s.radiusLg,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          border: Border.all(color: c.borderHairline),
                        ),
                        child: RepaintBoundary(
                          child: RTCVideoView(
                            ctrl.rtc.localCameraRenderer,
                            mirror: call.isFrontCamera,
                            objectFit: RTCVideoViewObjectFit
                                .RTCVideoViewObjectFitCover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: s.sm),
              Container(
                padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: s.radiusPill,
                  border: Border.all(color: c.borderHairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      call.phase == RtcConnectionPhase.reconnecting
                          ? Icons.wifi_tethering_error_rounded
                          : (call.partnerInRoom
                              ? Icons.videocam_off_outlined
                              : Icons.hourglass_top_rounded),
                      size: 16,
                      color: call.phase == RtcConnectionPhase.reconnecting
                          ? c.statusWarn
                          : c.textSecondary,
                    ),
                    SizedBox(width: s.xs),
                    Flexible(
                      child: Text(
                        call.phase == RtcConnectionPhase.reconnecting
                            ? 'Menyambungkan ulang sinyal...'
                            : (call.partnerInRoom
                                ? 'Kamera $partnerName sedang dimatikan'
                                : 'Menunggu $partnerName masuk ruang...'),
                        style: t.bodySm,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Case 3: Cozy audio-first living room view with Kopi & Mochi
    final partnerLevelListenable = _MappedLevelListenable(
      ctrl.audioMixer.audioLevels,
      (snap) => snap.partnerVoiceLevel,
    );
    final localLevelListenable = _MappedLevelListenable(
      ctrl.audioMixer.audioLevels,
      (snap) => snap.localMicLevel,
    );

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(s.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: s.xl,
              runSpacing: s.lg,
              children: [
                Column(
                  children: [
                    MascotAvatarBadge(
                      character: mascotForUserSlot(ctrl.selfUser?.id ?? 1),
                      mood: MascotMood.online,
                      size: 88,
                      showPresenceDot: false,
                      audioLevelListenable: localLevelListenable,
                    ),
                    SizedBox(height: s.xs),
                    Text(
                      ctrl.selfUser?.displayName ?? 'Kamu',
                      style: t.titleSm,
                    ),
                  ],
                ),
                if (call.partnerInRoom)
                  Column(
                    children: [
                      MascotAvatarBadge(
                        character: mascotForUserSlot(ctrl.partnerUser?.id ?? 2),
                        mood: MascotMood.online,
                        size: 88,
                        showPresenceDot: false,
                        audioLevelListenable: partnerLevelListenable,
                      ),
                      SizedBox(height: s.xs),
                      Text(partnerName, style: t.titleSm),
                    ],
                  ),
              ],
            ),
            SizedBox(height: s.lg),
            Text(
              call.phase == RtcConnectionPhase.reconnecting
                  ? 'Sinyal lagi goyang, nyambungin ulang pelan-pelan...'
                  : (call.partnerInRoom
                      ? 'Kamera $partnerName sedang dimatikan · Suara aktif'
                      : 'Menunggu $partnerName masuk ruang...'),
              style: t.bodySm,
              textAlign: TextAlign.center,
            ),
            if (!call.partnerInRoom) ...[
              SizedBox(height: s.md),
              OutlinedButton.icon(
                onPressed: () => ctrl.ringPartner(callMode: 'voice'),
                icon: Icon(
                  Icons.notifications_active_outlined,
                  color: c.accentPrimary,
                  size: 18,
                ),
                label: Text('Panggil $partnerName'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openAudioMixer(BuildContext context, String partnerName) async {
    final ctrl = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DualAudioMixerSheet(
        partnerName: partnerName,
        mixer: ctrl.audioMixer,
        audioRoutes: ctrl.platform.audioRoutes,
        onAudioPresetChanged: (preset) => ctrl.rtc.setAudioPreset(preset),
      ),
    );
  }

  Future<void> _openNobarPicker(BuildContext context) async {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.all(s.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Pilih Mode Nobar', style: t.titleMd),
                SizedBox(height: s.md),
                _NobarOptionTile(
                  icon: Icons.play_circle_outline_rounded,
                  title: AppCopy.nobarYoutubeTitle,
                  subtitle: AppCopy.nobarYoutubeDesc,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _promptYouTubeUrl(context);
                  },
                ),
                SizedBox(height: s.xs),
                _NobarOptionTile(
                  icon: Icons.movie_creation_outlined,
                  title: AppCopy.nobarLocalTitle,
                  subtitle: AppCopy.nobarLocalDesc,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _pickLocalFileForSync(isJoining: false);
                  },
                ),
                SizedBox(height: s.xs),
                _NobarOptionTile(
                  icon: Icons.screen_share_outlined,
                  title: ctrl.rtc.state.value.screenOn
                      ? 'Hentikan Share Layar'
                      : AppCopy.nobarScreenTitle,
                  subtitle: AppCopy.nobarScreenDesc,
                  highlightColor:
                      ctrl.rtc.state.value.screenOn ? c.statusDanger : null,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    if (ctrl.rtc.state.value.screenOn) {
                      unawaited(ctrl.rtc.stopScreenShare());
                    } else {
                      unawaited(_startScreenShareFlow(context));
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _promptYouTubeUrl(BuildContext context) async {
    final urlCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mulai YouTube Sync', style: ctx.text.titleMd),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Link atau ID YouTube',
                hintText: 'https://youtu.be/...',
              ),
            ),
            SizedBox(height: ctx.space.sm),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Judul (opsional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Tonton Bareng'),
          ),
        ],
      ),
    );
    if (ok == true && urlCtrl.text.trim().isNotEmpty) {
      await widget.controller.watchSync.startYouTubeSession(
        urlCtrl.text.trim(),
        title: titleCtrl.text.trim(),
      );
    }
    urlCtrl.dispose();
    titleCtrl.dispose();
  }

  Future<void> _pickLocalFileForSync({required bool isJoining}) async {
    final result = await FilePicker.platform.pickFiles(type: FileType.video);
    final path = result?.files.single.path;
    if (path == null) return;
    if (isJoining) {
      await widget.controller.watchSync.selectMatchingLocalFile(path);
    } else {
      await widget.controller.watchSync.startLocalFileSession(path);
    }
  }

  Future<void> _startScreenShareFlow(BuildContext context) async {
    final ctrl = widget.controller;
    if (!kIsWeb && Platform.isWindows) {
      final sources = await ctrl.rtc.listDesktopCaptureSources();
      if (!context.mounted) return;
      if (sources.isNotEmpty) {
        final chosen = await showDialog<DesktopCapturerSource>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              'Pilih Layar / Jendela (1080p60)',
              style: ctx.text.titleMd,
            ),
            content: SizedBox(
              width: 420,
              height: 300,
              child: ListView.separated(
                itemCount: sources.length,
                separatorBuilder: (_, __) => const Divider(),
                itemBuilder: (_, idx) {
                  final src = sources[idx];
                  return ListTile(
                    leading: Icon(
                      src.type == SourceType.Screen
                          ? Icons.desktop_windows_rounded
                          : Icons.web_asset_rounded,
                    ),
                    title: Text(src.name),
                    onTap: () => Navigator.of(ctx).pop(src),
                  );
                },
              ),
            ),
          ),
        );
        if (chosen == null) return;
        await ctrl.rtc.startScreenShare(desktopSourceId: chosen.id);
        return;
      }
    }
    await ctrl.rtc.startScreenShare();
  }
}

class _SplitCameraTile extends StatelessWidget {
  const _SplitCameraTile({
    required this.label,
    required this.isPartner,
    required this.hasVideo,
    required this.renderer,
    required this.userId,
    required this.audioLevelListenable,
    this.mirror = false,
  });

  final String label;
  final bool isPartner;
  final bool hasVideo;
  final RTCVideoRenderer renderer;
  final int userId;
  final ValueListenable<double> audioLevelListenable;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ClipRRect(
      borderRadius: s.radiusMd,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.bgSurface,
          border: Border.all(color: c.borderHairline),
          borderRadius: s.radiusMd,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasVideo)
              RepaintBoundary(
                child: RTCVideoView(
                  renderer,
                  mirror: mirror,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              )
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MascotAvatarBadge(
                      character: mascotForUserSlot(userId),
                      mood: isPartner ? MascotMood.nobar : MascotMood.online,
                      size: 48,
                      showPresenceDot: false,
                      audioLevelListenable: audioLevelListenable,
                    ),
                    if (isPartner) ...[
                      SizedBox(height: s.xxs),
                      Text(
                        'Kamera mati',
                        style: t.overline.copyWith(color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
            Positioned(
              left: s.xs,
              bottom: s.xs,
              right: s.xs,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: s.xs,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.videoScrim,
                    borderRadius: s.radiusSm,
                  ),
                  child: Text(
                    label,
                    style: t.overline.copyWith(color: c.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveRoomStatusChip extends StatelessWidget {
  const _LiveRoomStatusChip({
    required this.label,
    required this.connected,
    required this.durationListenable,
  });

  final String label;
  final bool connected;
  final ValueListenable<int> durationListenable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
      decoration: BoxDecoration(
        color: c.bgSurface.withValues(alpha: 0.92),
        borderRadius: s.radiusPill,
        border: Border.all(color: c.borderHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: connected ? c.statusOnline : c.statusWarn,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: s.xs),
          Text(label, style: t.labelSm.copyWith(color: c.textPrimary)),
          SizedBox(width: s.xs),
          ValueListenableBuilder<int>(
            valueListenable: durationListenable,
            builder: (_, sec, __) => Text(
              formatCallDuration(sec),
              style: t.monoSm,
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorTriggerButton extends StatelessWidget {
  const _InspectorTriggerButton({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<bool>(
      valueListenable: controller.techInspectorUnlocked,
      builder: (_, unlocked, __) {
        if (!unlocked) return const SizedBox.shrink();
        return IconButton(
          tooltip: 'WebRTC Inspector (Ctrl+Shift+D)',
          onPressed: controller.toggleTechInspectorShortcut,
          icon: Icon(Icons.terminal_rounded, color: c.accentPrimary),
        );
      },
    );
  }
}

class _InCallChatIconButton extends StatelessWidget {
  const _InCallChatIconButton({
    required this.unreadListenable,
    required this.onTap,
  });

  final ValueListenable<int> unreadListenable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<int>(
      valueListenable: unreadListenable,
      builder: (_, unread, __) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              tooltip: 'Buka obrolan saat panggilan',
              onPressed: onTap,
              icon: Icon(
                Icons.chat_bubble_outline_rounded,
                color: c.textPrimary,
              ),
            ),
            if (unread > 0)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: c.accentPartner,
                    borderRadius: context.space.radiusPill,
                  ),
                  child: Text(
                    unread > 9 ? '9+' : '$unread',
                    style: context.text.overline.copyWith(
                      color: c.accentOnPrimary,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TurnRelayBanner extends StatelessWidget {
  const _TurnRelayBanner({
    required this.controller,
    required this.hasWatchSync,
    required this.onSwitchToSync,
  });

  final AppController controller;
  final bool hasWatchSync;
  final VoidCallback onSwitchToSync;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ValueListenableBuilder<RelayAdvisoryState>(
      valueListenable: controller.rtc.telemetry.relayAdvisory,
      builder: (_, relay, __) {
        if (!relay.suggestWatchSync || hasWatchSync) {
          return const SizedBox.shrink();
        }
        return Container(
          margin: EdgeInsets.fromLTRB(s.sm, s.xs, s.sm, 0),
          padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: s.radiusMd,
            border: Border.all(color: c.statusWarn.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  AppCopy.turnRelaySuggestion,
                  style: t.bodySm.copyWith(color: c.textPrimary),
                ),
              ),
              SizedBox(width: s.xs),
              FilledButton(
                onPressed: onSwitchToSync,
                child: const Text(AppCopy.switchToSync),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _QuickReactionsBar extends StatelessWidget {
  const _QuickReactionsBar({required this.onReact});

  final ValueChanged<String> onReact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: AppCopy.quickReactions.map((emoji) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: s.xxs),
            child: Semantics(
              button: true,
              label: 'Kirim reaksi $emoji',
              child: InkWell(
                borderRadius: s.radiusPill,
                onTap: () => onReact(emoji),
                child: Container(
                  constraints: BoxConstraints(
                    minWidth: s.minTouchTarget,
                    minHeight: s.minTouchTarget,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.bgSurface.withValues(alpha: 0.9),
                    borderRadius: s.radiusPill,
                    border: Border.all(color: c.borderHairline),
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 18)),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

class _ReadyBadge extends StatelessWidget {
  const _ReadyBadge({required this.label, required this.ready});

  final String label;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final color = ready ? c.statusOnline : c.textSecondary;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xxs + 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: s.radiusPill,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ready ? Icons.check_circle_rounded : Icons.schedule_rounded,
            size: 14,
            color: color,
          ),
          SizedBox(width: s.xxs),
          Text(label, style: t.labelSm.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _IdleRoomView extends StatelessWidget {
  const _IdleRoomView({required this.controller, required this.call});

  final AppController controller;
  final RtcCallState call;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final partnerName = controller.partnerUser?.displayName ?? 'Pasanganmu';
    final partnerInside = call.partnerInRoom ||
        (controller.widgetSnapshot?.inVoiceRoom ?? false);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(s.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MochiKopiPair(width: 210, height: 128),
              SizedBox(height: s.md),
              Text(
                partnerInside
                    ? AppCopy.partnerInsideBanner(partnerName)
                    : AppCopy.roomIdleBanner,
                style: t.displayMd,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: s.xs),
              Text(
                partnerInside
                    ? 'Langsung gabung suara dulu, kamera mati otomatis biar santai.'
                    : 'Masuk duluan biar santai, atau panggil dia biar langsung nyusul.',
                style: t.bodySm,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: s.lg),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: s.sm,
                runSpacing: s.sm,
                children: [
                  FilledButton.icon(
                    onPressed: () => controller.joinRuangBerdua(),
                    icon: const Icon(Icons.headphones_rounded, size: 20),
                    label: Text(
                      partnerInside ? AppCopy.joinNowCta : AppCopy.joinRoomCta,
                    ),
                  ),
                  if (!partnerInside)
                    OutlinedButton.icon(
                      onPressed: () =>
                          controller.ringPartner(callMode: 'voice'),
                      icon: Icon(
                        Icons.call_rounded,
                        size: 20,
                        color: c.accentPartner,
                      ),
                      label: const Text(AppCopy.ringPartnerCta),
                    ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        controller.joinRuangBerdua(sleepMode: true),
                    icon: Icon(
                      Icons.nightlight_round,
                      size: 18,
                      color: c.statusSleep,
                    ),
                    label: const Text(AppCopy.sleepModeLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// True `#000000` OLED **Sleep Video Call** screen ("Lampu Mati"):
/// - Keeps camera LIVE and toggleable in OLED mode (never kills camera!)
/// - When video is active: dimmed video + auto-hiding tap HUD + dim clock
/// - When video is off: sleeping Kopi & Mochi + dim clock + Mute + Camera + Bangun
class _SleepModeView extends StatefulWidget {
  const _SleepModeView({required this.controller, required this.call});

  final AppController controller;
  final RtcCallState call;

  @override
  State<_SleepModeView> createState() => _SleepModeViewState();
}

class _SleepModeViewState extends State<_SleepModeView> {
  bool _controlsVisible = true;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final call = widget.call;
    final hasAnyVideo = call.remoteCameraActive || call.camOn;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _controlsVisible = !_controlsVisible),
      onDoubleTap: () => ctrl.toggleSleepMode(false),
      child: ColoredBox(
        color: c.bgCanvas,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Live dimmed video background when Sleep Video Call camera is active
            if (hasAnyVideo)
              Opacity(
                opacity: 0.72,
                child: RepaintBoundary(
                  child: RTCVideoView(
                    call.remoteCameraActive
                        ? ctrl.rtc.remoteCameraRenderer
                        : ctrl.rtc.localCameraRenderer,
                    mirror: !call.remoteCameraActive && call.isFrontCamera,
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
              ),

            // Dim OLED overlay / Sleeping Kopi & Mochi
            SafeArea(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(s.xl),
                  child: Column(
                    mainAxisAlignment: hasAnyVideo
                        ? MainAxisAlignment.end
                        : MainAxisAlignment.center,
                    children: [
                      if (!hasAnyVideo) ...[
                        const MochiKopiPair(
                          width: 220,
                          height: 136,
                          sleeping: true,
                        ),
                        SizedBox(height: s.lg),
                      ],
                      ValueListenableBuilder<int>(
                        valueListenable: ctrl.callDurationSeconds,
                        builder: (_, sec, __) => Text(
                          formatCallDuration(sec),
                          style: t.monoLg.copyWith(fontSize: 38),
                        ),
                      ),
                      SizedBox(height: s.xs),
                      Text(AppCopy.sleepModeSubtitle, style: t.bodySm),
                      SizedBox(height: s.lg),
                      AnimatedOpacity(
                        opacity: _controlsVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: !_controlsVisible,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: s.xs,
                            runSpacing: s.xs,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => ctrl.toggleMuteWithFx(),
                                icon: Icon(
                                  call.muted
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  call.muted ? 'Mic Mati' : 'Mode Bisik',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => ctrl.rtc.toggleCamera(),
                                icon: Icon(
                                  call.camOn
                                      ? Icons.videocam_rounded
                                      : Icons.videocam_off_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  call.camOn ? 'Kamera Nyala' : 'Kamera',
                                ),
                              ),
                              if (call.camOn)
                                OutlinedButton.icon(
                                  onPressed: ctrl.switchCamera,
                                  icon: const Icon(
                                    Icons.cameraswitch_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    call.isFrontCamera ? 'Belakang' : 'Depan',
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => ctrl.toggleSleepMode(false),
                                icon: const Icon(
                                  Icons.wb_sunny_outlined,
                                  size: 18,
                                ),
                                label: const Text('Bangun'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: s.md),
                      Text(AppCopy.sleepExitHint, style: t.overline),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen warm Incoming Call overlay (64dp+ touch targets).
class IncomingCallOverlay extends StatelessWidget {
  const IncomingCallOverlay({
    super.key,
    required this.ring,
    required this.onAcceptVoice,
    required this.onAcceptVideo,
    required this.onDecline,
  });

  final CallIncomingPayload ring;
  final VoidCallback onAcceptVoice;
  final VoidCallback onAcceptVideo;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Material(
      color: c.bgCanvas,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(s.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: EdgeInsets.all(s.md),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.accentSoft.withValues(alpha: 0.7),
                    border: Border.all(
                      color: c.accentPrimary.withValues(alpha: 0.5),
                      width: 2,
                    ),
                  ),
                  child: MascotAvatarBadge(
                    character: mascotForUserSlot(ring.callerId),
                    mood: ring.callMode == 'nobar'
                        ? MascotMood.nobar
                        : MascotMood.kangen,
                    size: 96,
                    showPresenceDot: false,
                  ),
                ),
                SizedBox(height: s.lg),
                Text(ring.callerName, style: t.displayLg),
                SizedBox(height: s.xs),
                Text(
                  AppCopy.incomingCallSubtitle(ring.callerName, ring.callMode),
                  style: t.bodyMd.copyWith(color: c.textSecondary),
                ),
                SizedBox(height: s.xxl),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: s.lg,
                  runSpacing: s.md,
                  children: [
                    _BigRingButton(
                      icon: Icons.call_end_rounded,
                      label: AppCopy.declineLater,
                      background: c.statusDanger,
                      foreground: c.accentOnPrimary,
                      onTap: onDecline,
                    ),
                    _BigRingButton(
                      icon: Icons.call_rounded,
                      label: AppCopy.acceptVoice,
                      background: c.statusOnline,
                      foreground: c.accentOnPrimary,
                      onTap: onAcceptVoice,
                    ),
                    _BigRingButton(
                      icon: Icons.videocam_rounded,
                      label: AppCopy.acceptVideo,
                      background: c.accentPrimary,
                      foreground: c.accentOnPrimary,
                      onTap: onAcceptVideo,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WatchSyncBar extends StatelessWidget {
  const _WatchSyncBar({
    required this.syncUi,
    required this.partnerName,
    required this.engine,
    required this.onPickMatchingLocalFile,
  });

  final WatchSyncUiState syncUi;
  final String partnerName;
  final WatchSyncEngine engine;
  final VoidCallback onPickMatchingLocalFile;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final remote = syncUi.remoteState;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: s.radiusMd,
        border: Border.all(color: c.borderHairline),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: remote.isPlaying ? 'Jeda Nobar' : 'Putar Bareng',
            onPressed: remote.isPlaying
                ? engine.requestPause
                : engine.requestPlay,
            icon: Icon(
              remote.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: c.accentPrimary,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  remote.title.isNotEmpty ? remote.title : 'Nobar Sync',
                  style: t.labelMd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  syncUi.statusMessage ?? AppCopy.syncedPill,
                  style: t.bodySm.copyWith(fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (remote.isLocalFile && syncUi.localFilePath == null)
            TextButton(
              onPressed: onPickMatchingLocalFile,
              child: const Text('Pilih File'),
            ),
          IconButton(
            tooltip: 'Mundur -200ms (sinkron Bluetooth)',
            onPressed: () => engine.nudgeManualOffsetMs(-200),
            icon: const Icon(Icons.replay_5_rounded, size: 18),
          ),
          IconButton(
            tooltip: 'Maju +200ms (sinkron Bluetooth)',
            onPressed: () => engine.nudgeManualOffsetMs(200),
            icon: const Icon(Icons.forward_5_rounded, size: 18),
          ),
          IconButton(
            tooltip: 'Tutup Nobar Sync',
            onPressed: engine.closeSession,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _CallControlBtn extends StatelessWidget {
  const _CallControlBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final bg = active ? (activeColor ?? c.accentPrimary) : c.bgCanvas;
    final fg = active ? c.accentOnPrimary : c.textPrimary;

    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: s.radiusPill,
            side: BorderSide(
              color: active ? Colors.transparent : c.borderHairline,
            ),
          ),
          child: InkWell(
            borderRadius: s.radiusPill,
            onTap: onTap,
            child: SizedBox(
              width: s.minTouchTarget,
              height: s.minTouchTarget,
              child: Icon(icon, color: fg, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

class _BigRingButton extends StatelessWidget {
  const _BigRingButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: background,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 68,
                height: 68,
                child: Icon(icon, color: foreground, size: 30),
              ),
            ),
          ),
        ),
        SizedBox(height: context.space.xs),
        Text(label, style: context.text.labelSm),
      ],
    );
  }
}

class _NobarOptionTile extends StatelessWidget {
  const _NobarOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlightColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final accent = highlightColor ?? c.accentPrimary;

    return InkWell(
      borderRadius: s.radiusMd,
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: s.minTouchTarget),
        padding: EdgeInsets.all(s.sm),
        decoration: BoxDecoration(
          color: c.bgCanvas,
          borderRadius: s.radiusMd,
          border: Border.all(color: c.borderHairline),
        ),
        child: Row(
          children: [
            Icon(icon, color: accent, size: 24),
            SizedBox(width: s.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.titleSm),
                  Text(subtitle, style: t.bodySm),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Lightweight ValueListenable projection so avatar VU rings read a single double.
class _MappedLevelListenable extends ValueListenable<double> {
  _MappedLevelListenable(this._source, this._selector);

  final ValueListenable<AudioLevelsSnapshot> _source;
  final double Function(AudioLevelsSnapshot) _selector;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _source.removeListener(listener);

  @override
  double get value => _selector(_source.value);
}
