import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/rtc/rtc.dart';
import '../../theme/app_theme.dart';
import '../mascots/mascot_widgets.dart';
import '../state/app_controller.dart';

/// Draggable In-App Floating Video Miniplayer shown whenever the user is in an
/// active call (`inRoom`) and navigates to another section (Obrolan / Kita / Studio)
/// inside the app (v1.4.0).
class InAppCallMiniplayer extends StatefulWidget {
  const InAppCallMiniplayer({
    super.key,
    required this.controller,
    required this.onReturnToRoom,
  });

  final AppController controller;
  final VoidCallback onReturnToRoom;

  @override
  State<InAppCallMiniplayer> createState() => _InAppCallMiniplayerState();
}

class _InAppCallMiniplayerState extends State<InAppCallMiniplayer> {
  Alignment _corner = Alignment.bottomRight;
  Offset _dragDelta = Offset.zero;
  bool _dragging = false;

  void _snapCorner(Size areaSize, Offset globalEnd) {
    final dx = globalEnd.dx / (areaSize.width <= 0 ? 1 : areaSize.width);
    final dy = globalEnd.dy / (areaSize.height <= 0 ? 1 : areaSize.height);
    setState(() {
      _dragging = false;
      _dragDelta = Offset.zero;
      if (dy < 0.45) {
        _corner = dx < 0.5 ? Alignment.topLeft : Alignment.topRight;
      } else {
        _corner = dx < 0.5 ? Alignment.bottomLeft : Alignment.bottomRight;
      }
    });
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ValueListenableBuilder<RtcCallState>(
      valueListenable: ctrl.rtc.state,
      builder: (context, call, _) {
        if (!call.inRoom) return const SizedBox.shrink();

        final showRemoteScreen = call.remoteScreenActive;
        final showRemoteCam = !showRemoteScreen && call.remoteCameraActive;
        final hasVideo = showRemoteScreen || showRemoteCam;
        final partnerName = ctrl.partnerUser?.displayName ?? 'Pasangan';

        final miniW = showRemoteScreen ? 156.0 : 108.0;
        final miniH = showRemoteScreen ? 96.0 : 156.0;

        return LayoutBuilder(
          builder: (context, constraints) {
            return AnimatedAlign(
              duration: _dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: _corner,
              child: Transform.translate(
                offset: _dragDelta,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    s.md,
                    72,
                    s.md,
                    82,
                  ),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.onReturnToRoom();
                    },
                    onPanStart: (_) => setState(() => _dragging = true),
                    onPanUpdate: (d) =>
                        setState(() => _dragDelta += d.delta),
                    onPanEnd: (d) {
                      final box = context.findRenderObject() as RenderBox?;
                      final size = box?.size ??
                          Size(constraints.maxWidth, constraints.maxHeight);
                      final center = Offset(
                        (_corner.x + 1) * 0.5 * size.width + _dragDelta.dx,
                        (_corner.y + 1) * 0.5 * size.height + _dragDelta.dy,
                      );
                      _snapCorner(size, center);
                    },
                    child: RepaintBoundary(
                      child: Material(
                        elevation: 8,
                        shadowColor: Colors.black54,
                        borderRadius: s.radiusLg,
                        color: c.bgSurface,
                        child: Container(
                          width: miniW,
                          height: miniH,
                          decoration: BoxDecoration(
                            borderRadius: s.radiusLg,
                            border: Border.all(
                              color: c.accentPrimary.withValues(alpha: 0.75),
                              width: 1.5,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (showRemoteScreen)
                                RTCVideoView(
                                  ctrl.rtc.remoteScreenRenderer,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitContain,
                                )
                              else if (showRemoteCam)
                                RTCVideoView(
                                  ctrl.rtc.remoteCameraRenderer,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitCover,
                                )
                              else
                                ColoredBox(
                                  color: c.bgRail,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        MascotAvatarBadge(
                                          character: mascotForUserSlot(
                                            ctrl.partnerUser?.id ?? 2,
                                          ),
                                          mood: call.partnerInRoom
                                              ? MascotMood.online
                                              : MascotMood.offline,
                                          size: 42,
                                          showPresenceDot: false,
                                        ),
                                        SizedBox(height: s.xxs),
                                        Text(
                                          call.partnerInRoom
                                              ? 'Kamera mati'
                                              : partnerName,
                                          style: t.overline.copyWith(
                                            color: c.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                              // Top-left live dot + timer
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.videoScrim,
                                    borderRadius: s.radiusPill,
                                  ),
                                  child: ValueListenableBuilder<int>(
                                    valueListenable: ctrl.callDurationSeconds,
                                    builder: (_, totalSec, __) {
                                      final mm = ((totalSec % 3600) ~/ 60)
                                          .toString()
                                          .padLeft(2, '0');
                                      final ss = (totalSec % 60)
                                          .toString()
                                          .padLeft(2, '0');
                                      return Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: c.statusOnline,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '$mm:$ss',
                                            style: t.monoSm.copyWith(
                                              fontSize: 10,
                                              color: c.textPrimary,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),

                              // Bottom quick mute + expand indicator
                              Positioned(
                                left: 6,
                                right: 6,
                                bottom: 6,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    GestureDetector(
                                      onTap: () {
                                        ctrl.toggleMuteWithFx();
                                      },
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: call.muted
                                              ? c.statusDanger
                                              : c.videoScrim,
                                        ),
                                        child: Icon(
                                          call.muted
                                              ? Icons.mic_off_rounded
                                              : Icons.mic_rounded,
                                          size: 16,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (hasVideo)
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: c.videoScrim,
                                        ),
                                        child: Icon(
                                          Icons.open_in_full_rounded,
                                          size: 14,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                  ],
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
            );
          },
        );
      },
    );
  }
}
