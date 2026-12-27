import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';

/// Developer-only WebRTC / Server Telemetry Inspector.
/// 100% hidden by default for the non-tech partner; unlocked via 7x version tap
/// or `Ctrl+Shift+D`. Subscribes to isolated [ValueListenable] leaf updates so
/// parent video widgets undergo ZERO rebuilds.
class TechInspectorPanel extends StatelessWidget {
  const TechInspectorPanel({
    super.key,
    required this.telemetryListenable,
    required this.wsRttListenable,
    required this.onClose,
    this.onRequestIceRestart,
  });

  final ValueListenable<RtcTelemetrySnapshot> telemetryListenable;
  final ValueListenable<int> wsRttListenable;
  final VoidCallback onClose;
  final VoidCallback? onRequestIceRestart;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return RepaintBoundary(
      child: Material(
        color: c.bgRail,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c.borderHairline)),
          ),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: s.md,
                    vertical: s.sm,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.terminal_rounded,
                        size: 18,
                        color: c.accentPrimary,
                      ),
                      SizedBox(width: s.xs),
                      Expanded(
                        child: Text(
                          'WebRTC / Server Inspector',
                          style: t.monoMd.copyWith(color: c.accentPrimary),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tutup Inspector',
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ValueListenableBuilder<RtcTelemetrySnapshot>(
                    valueListenable: telemetryListenable,
                    builder: (context, snap, _) {
                      final srv = snap.serverStats;
                      return ListView(
                        padding: EdgeInsets.all(s.md),
                        children: [
                          _SectionHeader(title: 'ICE & TRANSPORT'),
                          _MonoRow('ICE State', snap.iceConnectionState),
                          _MonoRow('Route', snap.routeLabel),
                          _MonoRow(
                            'Protocol',
                            snap.transportProtocol.isEmpty
                                ? '—'
                                : snap.transportProtocol.toUpperCase(),
                          ),
                          _MonoRow(
                            'TURN Cap',
                            snap.turnCapActive ? 'ACTIVE (~2.8 Mbps)' : 'off',
                            highlight: snap.turnCapActive ? c.statusWarn : null,
                          ),
                          ValueListenableBuilder<int>(
                            valueListenable: wsRttListenable,
                            builder: (_, wsRtt, __) =>
                                _MonoRow('WS Clock RTT', '$wsRtt ms'),
                          ),
                          SizedBox(height: s.md),
                          _SectionHeader(title: 'MEDIA & QUALITY'),
                          _MonoRow(
                            'RTC RTT',
                            '${snap.rttMs.toStringAsFixed(1)} ms',
                          ),
                          _MonoRow(
                            'Audio Jitter',
                            '${snap.audioJitterMs.toStringAsFixed(1)} ms',
                          ),
                          _MonoRow(
                            'Packet Loss',
                            '${snap.packetLossPercent.toStringAsFixed(2)}%',
                            highlight: snap.packetLossPercent > 2.5
                                ? c.statusDanger
                                : null,
                          ),
                          _MonoRow(
                            'Video Codec',
                            snap.videoCodec.isEmpty ? '—' : snap.videoCodec,
                          ),
                          _MonoRow(
                            'Audio Codec',
                            snap.audioCodec.isEmpty ? '—' : snap.audioCodec,
                          ),
                          _MonoRow(
                            'Video Res / FPS',
                            '${snap.resolutionLabel} @ ${snap.videoFps.toStringAsFixed(0)} fps',
                          ),
                          _MonoRow(
                            'Video TX / RX',
                            '${snap.outboundVideoKbps.toStringAsFixed(0)} / ${snap.inboundVideoKbps.toStringAsFixed(0)} kbps',
                          ),
                          _MonoRow(
                            'Audio TX / RX',
                            '${snap.outboundAudioKbps.toStringAsFixed(0)} / ${snap.inboundAudioKbps.toStringAsFixed(0)} kbps',
                          ),
                          _MonoRow(
                            'Limitation',
                            snap.qualityLimitationReason,
                          ),
                          SizedBox(height: s.md),
                          _SectionHeader(title: 'GO SERVER & EMBEDDED TURN'),
                          if (srv == null)
                            Text(
                              'Menunggu telemetry.server_stats...',
                              style: t.monoSm,
                            )
                          else ...[
                            _MonoRow('Goroutines', '${srv.goroutines}'),
                            _MonoRow(
                              'Heap Alloc',
                              '${srv.memAllocMb.toStringAsFixed(1)} MB',
                            ),
                            _MonoRow(
                              'TURN Allocs',
                              '${srv.turnActiveAllocs}',
                            ),
                            _MonoRow(
                              'TURN RX / TX',
                              '${(srv.turnRxBps / 1000).toStringAsFixed(1)} / ${(srv.turnTxBps / 1000).toStringAsFixed(1)} kbps',
                            ),
                            _MonoRow('Devices', '${srv.connectedDevices}'),
                            _MonoRow('Uptime', '${srv.uptimeSec}s'),
                          ],
                          if (onRequestIceRestart != null) ...[
                            SizedBox(height: s.lg),
                            OutlinedButton.icon(
                              onPressed: onRequestIceRestart,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Trigger ICE Restart'),
                            ),
                          ],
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
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.space.xs),
      child: Text(
        title,
        style: context.text.overline.copyWith(
          color: context.colors.accentPrimary,
        ),
      ),
    );
  }
}

class _MonoRow extends StatelessWidget {
  const _MonoRow(this.label, this.value, {this.highlight});

  final String label;
  final String value;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.text;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.space.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: t.monoSm)),
          SizedBox(width: context.space.xs),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: t.monoSm.copyWith(
                color: highlight ?? context.colors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
