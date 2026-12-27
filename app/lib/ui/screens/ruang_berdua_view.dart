import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

/// **Ruang Berdua** — Voice, Video, 1080p60 Screen Share, Watch-Sync Cinema
/// (YouTube + Local File), Draggable PiP, Dual Audio Mixer, and OLED Sleep Mode.
///
/// 60/120fps Performance Rules strictly enforced:
/// - ZERO `BackdropFilter` / `ImageFilter.blur` over video streams
/// - Every `RTCVideoView`, `Video`, and `InAppWebView` wrapped in `RepaintBoundary`
/// - Timers & VU meters isolated in leaf `ValueListenableBuilder`s
class RuangBerduaView extends StatefulWidget {
  const RuangBerduaView({
    super.key,
    required this.controller,
    this.isLandscapeCinema = false,
    this.onToggleChatDrawer,
  });

  final AppController controller;
  final bool isLandscapeCinema;
  final VoidCallback? onToggleChatDrawer;

  @override
  State<RuangBerduaView> createState() => _RuangBerduaViewState();
}

class _RuangBerduaViewState extends State<RuangBerduaView> {
  bool _hudVisible = true;
  Timer? _hudHideTimer;

  LocalFilePlayerAdapter? _localAdapter;
  YouTubePlayerAdapter? _ytAdapter;
  String? _ytLoopbackUrl;
  String? _loadedMediaId;

  @override
  void initState() {
    super.initState();
    widget.controller.watchSync.state.addListener(_onSyncStateChanged);
  }

  @override
  void dispose() {
    _hudHideTimer?.cancel();
    widget.controller.watchSync.state.removeListener(_onSyncStateChanged);
    _disposeSyncAdapters();
    super.dispose();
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
    setState(() => _hudVisible = !_hudVisible);
    _hudHideTimer?.cancel();
    if (_hudVisible) {
      _hudHideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted &&
            (widget.isLandscapeCinema || widget.controller.cinemaMode.value)) {
          setState(() => _hudVisible = false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ValueListenableBuilder<RtcCallState>(
      valueListenable: ctrl.rtc.state,
      builder: (context, call, _) {
        if (!call.inRoom) {
          return _IdleRoomView(controller: ctrl, call: call);
        }
        if (call.sleepMode) {
          return _SleepModeView(controller: ctrl, call: call);
        }
        return _buildActiveStage(context, call);
      },
    );
  }

  Widget _buildActiveStage(BuildContext context, RtcCallState call) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;
    final partner = ctrl.partnerUser;
    final partnerName = partner?.displayName ?? 'Pasanganmu';

    return ValueListenableBuilder<WatchSyncUiState>(
      valueListenable: ctrl.watchSync.state,
      builder: (context, syncUi, _) {
        final hasWatchSync = syncUi.isActive;
        final hasScreen = call.remoteScreenActive || call.screenOn;
        final hasPrimaryMedia = hasWatchSync || hasScreen;
        final showHud = _hudVisible || !hasPrimaryMedia;

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. Primary Video / Nobar / Cozy Voice Stage (tap to toggle HUD)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasPrimaryMedia ? _pokeHud : null,
              child: ColoredBox(
                color: c.bgCanvas,
                child: hasWatchSync
                    ? _buildWatchSyncViewport(context, syncUi, partnerName)
                    : hasScreen
                        ? _buildScreenShareViewport(call)
                        : _buildVoiceOrVideoDuoStage(context, call, partnerName),
              ),
            ),

            // 2. Draggable PiP Partner Camera / Voice Ring when Nobar or Screen Share active
            // Snaps strictly above subtitle safe-zone!
            if (hasPrimaryMedia)
              DraggablePipOverlay(
                width: widget.isLandscapeCinema ? 152 : 196,
                height: widget.isLandscapeCinema ? 96 : 124,
                subtitleSafeBottom: s.pipSubtitleSafeBottom,
                child: _buildPipContent(context, call, partnerName),
              ),

            // 3. Isolated Floating Reactions Overlay (RepaintBoundary)
            FloatingReactionOverlay(reactionStream: ctrl.reactionStream),

            // 4. Top Auto-Hiding HUD (gradient scrim — ZERO BackdropFilter!)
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
                                // Live room status pill + isolated 1Hz timer
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: s.sm,
                                    vertical: s.xs,
                                  ),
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
                                          color: call.phase ==
                                                  RtcConnectionPhase.connected
                                              ? c.statusOnline
                                              : c.statusWarn,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      SizedBox(width: s.xs),
                                      Text(
                                        hasWatchSync
                                            ? 'Nobar Sync'
                                            : hasScreen
                                                ? 'Share Layar'
                                                : AppCopy.roomTitle,
                                        style: t.labelSm.copyWith(
                                          color: c.textPrimary,
                                        ),
                                      ),
                                      SizedBox(width: s.xs),
                                      ValueListenableBuilder<int>(
                                        valueListenable:
                                            ctrl.callDurationSeconds,
                                        builder: (_, sec, __) => Text(
                                          formatCallDuration(sec),
                                          style: t.monoSm,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),

                                // Hidden Tech Inspector button — ONLY when unlocked!
                                ValueListenableBuilder<bool>(
                                  valueListenable: ctrl.techInspectorUnlocked,
                                  builder: (_, unlocked, __) {
                                    if (!unlocked) {
                                      return const SizedBox.shrink();
                                    }
                                    return IconButton(
                                      tooltip: 'WebRTC Inspector (Ctrl+Shift+D)',
                                      onPressed:
                                          ctrl.toggleTechInspectorShortcut,
                                      icon: Icon(
                                        Icons.terminal_rounded,
                                        color: c.accentPrimary,
                                      ),
                                    );
                                  },
                                ),

                                if (widget.onToggleChatDrawer != null)
                                  IconButton(
                                    tooltip: 'Buka obrolan samping',
                                    onPressed: widget.onToggleChatDrawer,
                                    icon: Icon(
                                      Icons.chat_bubble_outline_rounded,
                                      color: c.textPrimary,
                                    ),
                                  ),

                                if (hasPrimaryMedia && !widget.isLandscapeCinema)
                                  ValueListenableBuilder<bool>(
                                    valueListenable: ctrl.cinemaMode,
                                    builder: (_, isCinema, __) => IconButton(
                                      tooltip: isCinema
                                          ? 'Keluar Mode Bioskop (F)'
                                          : 'Mode Bioskop Penuh (F)',
                                      onPressed: () =>
                                          ctrl.cinemaMode.value = !isCinema,
                                      icon: Icon(
                                        isCinema
                                            ? Icons.fullscreen_exit_rounded
                                            : Icons.fullscreen_rounded,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),

                            // Friendly TURN Relay suggestion (zero jargon!)
                            ValueListenableBuilder<RelayAdvisoryState>(
                              valueListenable: ctrl.rtc.telemetry.relayAdvisory,
                              builder: (_, relay, __) {
                                if (!relay.suggestWatchSync || hasWatchSync) {
                                  return const SizedBox.shrink();
                                }
                                return Container(
                                  margin: EdgeInsets.only(top: s.xs),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: s.sm,
                                    vertical: s.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.bgSurface,
                                    borderRadius: s.radiusMd,
                                    border: Border.all(
                                      color: c.statusWarn.withValues(alpha: 0.5),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          AppCopy.turnRelaySuggestion,
                                          style: t.bodySm.copyWith(
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: s.xs),
                                      FilledButton(
                                        onPressed: () =>
                                            _openNobarPicker(context),
                                        child: const Text(AppCopy.switchToSync),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),

                            if (call.muted)
                              Container(
                                margin: EdgeInsets.only(top: s.xs),
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.sm,
                                  vertical: s.xxs + 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.bgSurface,
                                  borderRadius: s.radiusPill,
                                  border: Border.all(color: c.borderHairline),
                                ),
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

            // 5. Bottom Auto-Hiding Controls Pill (gradient scrim — ZERO BackdropFilter!)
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
                        padding: EdgeInsets.fromLTRB(s.md, s.md, s.md, s.sm),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Watch-Sync Transport Bar (Play/Pause/Offset/Close)
                            if (hasWatchSync)
                              _WatchSyncBar(
                                syncUi: syncUi,
                                partnerName: partnerName,
                                engine: ctrl.watchSync,
                                onPickMatchingLocalFile: () =>
                                    _pickLocalFileForSync(isJoining: true),
                              ),

                            // Quick Floating Emoji Reactions strip during Nobar
                            if (hasPrimaryMedia) ...[
                              SizedBox(height: s.xs),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: AppCopy.quickReactions.map((emoji) {
                                    return Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: s.xxs,
                                      ),
                                      child: Semantics(
                                        button: true,
                                        label: 'Kirim reaksi $emoji',
                                        child: InkWell(
                                          borderRadius: s.radiusPill,
                                          onTap: () =>
                                              ctrl.sendNobarReaction(emoji),
                                          child: Container(
                                            constraints: BoxConstraints(
                                              minWidth: s.minTouchTarget,
                                              minHeight: s.minTouchTarget,
                                            ),
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: c.bgSurface.withValues(
                                                alpha: 0.9,
                                              ),
                                              borderRadius: s.radiusPill,
                                              border: Border.all(
                                                color: c.borderHairline,
                                              ),
                                            ),
                                            child: Text(
                                              emoji,
                                              style:
                                                  const TextStyle(fontSize: 18),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(growable: false),
                                ),
                              ),
                            ],

                            SizedBox(height: s.xs),

                            // Primary Tactile Control Pill
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.sm,
                                  vertical: s.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: c.bgSurface,
                                  borderRadius: s.radiusPill,
                                  border: Border.all(color: c.borderHairline),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _CallControlBtn(
                                      icon: call.muted
                                          ? Icons.mic_off_rounded
                                          : Icons.mic_rounded,
                                      tooltip: call.muted
                                          ? 'Nyalakan mikrofon (M)'
                                          : 'Bisukan mikrofon (M)',
                                      active: call.muted,
                                      activeColor: c.statusDanger,
                                      onTap: () => ctrl.rtc.toggleMute(),
                                    ),
                                    SizedBox(width: s.xs),
                                    _CallControlBtn(
                                      icon: call.camOn
                                          ? Icons.videocam_rounded
                                          : Icons.videocam_off_outlined,
                                      tooltip: call.camOn
                                          ? 'Matikan kamera'
                                          : 'Nyalakan kamera',
                                      active: call.camOn,
                                      activeColor: c.accentPrimary,
                                      onTap: () => ctrl.rtc.toggleCamera(),
                                    ),
                                    SizedBox(width: s.xs),
                                    _CallControlBtn(
                                      icon: Icons.live_tv_rounded,
                                      tooltip: 'Mulai Nobar / Share Layar',
                                      active: hasPrimaryMedia,
                                      activeColor: c.accentPrimary,
                                      onTap: () => _openNobarPicker(context),
                                    ),
                                    SizedBox(width: s.xs),
                                    _CallControlBtn(
                                      icon: Icons.tune_rounded,
                                      tooltip: 'Mixer Suara & Auto-Ducking',
                                      onTap: () => _openAudioMixer(
                                        context,
                                        partnerName,
                                      ),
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
        );
      },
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

    return CuteEmptyIllustration(
      kind: EmptyMascotKind.watchlist,
      title: remote.title.isNotEmpty ? remote.title : 'Nobar Sync',
      message: remote.isLocalFile
          ? AppCopy.localFilePrompt(
              partnerName,
              remote.fileMeta?.name ?? remote.mediaId,
            )
          : AppCopy.waitingPartnerReady(partnerName),
      actionLabel: remote.isLocalFile ? 'Pilih File Lokal' : null,
      onAction:
          remote.isLocalFile ? () => _pickLocalFileForSync(isJoining: true) : null,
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
    String partnerName,
  ) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final ctrl = widget.controller;

    if (call.remoteCameraActive) {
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
              width: 140,
              height: 100,
              subtitleSafeBottom: s.pipSubtitleSafeBottom,
              child: RepaintBoundary(
                child: RTCVideoView(
                  ctrl.rtc.localCameraRenderer,
                  mirror: true,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ),
        ],
      );
    }

    // Warm cozy audio-first living room view with Kopi & Mochi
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
                Column(
                  children: [
                    MascotAvatarBadge(
                      character: mascotForUserSlot(ctrl.partnerUser?.id ?? 2),
                      mood: call.partnerInRoom
                          ? MascotMood.online
                          : MascotMood.offline,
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
              call.statusHint ??
                  (call.partnerInRoom
                      ? 'Lagi barengan di Ruang Berdua \u2661'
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

  Widget _buildPipContent(
    BuildContext context,
    RtcCallState call,
    String partnerName,
  ) {
    final c = context.colors;
    final t = context.text;
    final ctrl = widget.controller;

    if (call.remoteCameraActive) {
      return RTCVideoView(
        ctrl.rtc.remoteCameraRenderer,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      );
    }

    return ColoredBox(
      color: c.bgSurface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MascotAvatarBadge(
              character: mascotForUserSlot(ctrl.partnerUser?.id ?? 2),
              mood: MascotMood.nobar,
              size: 46,
              showPresenceDot: false,
              audioLevelListenable: _MappedLevelListenable(
                ctrl.audioMixer.audioLevels,
                (snap) => snap.partnerVoiceLevel,
              ),
            ),
            SizedBox(height: context.space.xxs),
            Text(
              partnerName,
              style: t.labelSm.copyWith(color: c.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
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
                Text('Pilih Mode Nobar \u{1F37F}', style: t.titleMd),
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
            title: Text('Pilih Layar / Jendela (1080p60)', style: ctx.text.titleMd),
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
                      label: Text(AppCopy.ringPartnerCta),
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

/// True `#000000` OLED Sleep-Call screen ("Lampu Mati") with dimmed Kopi & Mochi,
/// Whisper-Friendly audio preset badge, and leaf 1Hz duration clock.
class _SleepModeView extends StatelessWidget {
  const _SleepModeView({required this.controller, required this.call});

  final AppController controller;
  final RtcCallState call;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => controller.toggleSleepMode(false),
      child: ColoredBox(
        color: c.bgCanvas,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(s.xl),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const MochiKopiPair(width: 220, height: 136, sleeping: true),
                  SizedBox(height: s.lg),
                  ValueListenableBuilder<int>(
                    valueListenable: controller.callDurationSeconds,
                    builder: (_, sec, __) => Text(
                      formatCallDuration(sec),
                      style: t.monoLg.copyWith(fontSize: 38),
                    ),
                  ),
                  SizedBox(height: s.xs),
                  Text(AppCopy.sleepModeSubtitle, style: t.bodySm),
                  SizedBox(height: s.lg),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => controller.rtc.toggleMute(),
                        icon: Icon(
                          call.muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          size: 18,
                        ),
                        label: Text(call.muted ? 'Mic Mati' : 'Mode Bisik'),
                      ),
                      SizedBox(width: s.sm),
                      OutlinedButton.icon(
                        onPressed: () => controller.toggleSleepMode(false),
                        icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                        label: const Text('Bangun'),
                      ),
                    ],
                  ),
                  SizedBox(height: s.lg),
                  Text(AppCopy.sleepExitHint, style: t.overline),
                ],
              ),
            ),
          ),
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
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: s.radiusMd,
              ),
              child: Icon(icon, color: accent),
            ),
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
