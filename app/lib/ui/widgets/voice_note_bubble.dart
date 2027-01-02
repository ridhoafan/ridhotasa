import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';

/// Playable WhatsApp-style Voice Note Waveform Bubble with Play/Pause,
/// animated progress bars, duration counter, and 1x / 1.5x / 2x speed toggle.
/// Isolated in a [RepaintBoundary] so progress ticks never repaint sibling rows.
class VoiceNoteBubble extends StatefulWidget {
  const VoiceNoteBubble({
    super.key,
    required this.media,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.isSelf,
  });

  final MediaAttachment media;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final bool isSelf;

  @override
  State<VoiceNoteBubble> createState() => _VoiceNoteBubbleState();
}

class _VoiceNoteBubbleState extends State<VoiceNoteBubble> {
  static const List<double> _speeds = <double>[1.0, 1.5, 2.0];

  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  bool _playing = false;
  bool _loading = false;
  int _speedIndex = 0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _cachedPath;

  late final List<double> _bars;

  @override
  void initState() {
    super.initState();
    _duration = Duration(milliseconds: widget.media.durationMs ?? 0);
    _bars = _generateDeterministicBars(widget.media.id, count: 24);
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    try {
      _player?.dispose();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _togglePlay() async {
    HapticFeedback.selectionClick();
    if (_loading) return;

    if (_playing) {
      await _player?.pause();
      return;
    }

    setState(() => _loading = true);
    try {
      final path = await _ensureLocalAudioFile();
      if (path == null || !mounted) {
        setState(() => _loading = false);
        return;
      }

      if (_player == null) {
        _player = AudioPlayer(playerId: 'vn_${widget.media.id}');
        _stateSub = _player!.onPlayerStateChanged.listen((state) {
          if (!mounted) return;
          setState(() {
            _playing = state == PlayerState.playing;
            if (state == PlayerState.completed) {
              _position = Duration.zero;
            }
          });
        });
        _posSub = _player!.onPositionChanged.listen((pos) {
          if (mounted) setState(() => _position = pos);
        });
        _durSub = _player!.onDurationChanged.listen((dur) {
          if (mounted && dur.inMilliseconds > 0) {
            setState(() => _duration = dur);
          }
        });
      }

      await _player!.setPlaybackRate(_speeds[_speedIndex]);
      await _player!.play(DeviceFileSource(path));
    } catch (_) {
      // Safe no-op in headless test environments
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String?> _ensureLocalAudioFile() async {
    if (_cachedPath != null && File(_cachedPath!).existsSync()) {
      return _cachedPath;
    }
    final tempDir = await getTemporaryDirectory();
    final safeId = widget.media.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final outFile = File(
      '${tempDir.path}${Platform.pathSeparator}vn_cache_$safeId.m4a',
    );
    if (outFile.existsSync() && outFile.lengthSync() > 128) {
      _cachedPath = outFile.path;
      return _cachedPath;
    }
    final url = widget.resolveMediaUrl(widget.media.url);
    final resp = await http
        .get(Uri.parse(url), headers: widget.mediaHeaders)
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
    await outFile.writeAsBytes(resp.bodyBytes, flush: true);
    _cachedPath = outFile.path;
    return _cachedPath;
  }

  Future<void> _cycleSpeed() async {
    HapticFeedback.selectionClick();
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    try {
      await _player?.setPlaybackRate(_speeds[_speedIndex]);
    } catch (_) {}
  }

  static String _formatDuration(Duration d) {
    final total = d.inSeconds.clamp(0, 3599);
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static List<double> _generateDeterministicBars(String seed, {int count = 24}) {
    final rng = math.Random(seed.hashCode);
    return List<double>.generate(
      count,
      (i) {
        final wave = math.sin((i / count) * math.pi);
        return (0.22 + wave * 0.42 + rng.nextDouble() * 0.36).clamp(0.18, 1.0);
      },
      growable: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    final totalMs = math.max(1, _duration.inMilliseconds);
    final progress = (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final accent = widget.isSelf ? c.accentPrimary : c.accentPartner;
    final displayDur =
        _playing || _position.inMilliseconds > 0 ? _position : _duration;
    final speedVal = _speeds[_speedIndex];
    final speedText = speedVal == 1.0
        ? '1x'
        : speedVal == 2.0
            ? '2x'
            : '1.5x';

    return RepaintBoundary(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 210, maxWidth: 272),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: _playing ? 'Jeda pesan suara' : 'Putar pesan suara',
              child: Material(
                color: accent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _togglePlay,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: _loading
                        ? Padding(
                            padding: const EdgeInsets.all(12),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accentOnPrimary,
                            ),
                          )
                        : Icon(
                            _playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: c.accentOnPrimary,
                            size: 24,
                          ),
                  ),
                ),
              ),
            ),
            SizedBox(width: s.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 26,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: List.generate(_bars.length, (i) {
                        final filled = (i / _bars.length) <= progress;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: Align(
                              alignment: Alignment.center,
                              child: Container(
                                height: (24 * _bars[i]).clamp(4.0, 24.0),
                                decoration: BoxDecoration(
                                  color: filled
                                      ? accent
                                      : c.textMuted.withValues(alpha: 0.4),
                                  borderRadius: s.radiusPill,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  SizedBox(height: s.xxs),
                  Row(
                    children: [
                      Text(
                        _formatDuration(displayDur),
                        style: t.monoSm.copyWith(fontSize: 11),
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: s.radiusPill,
                        onTap: _cycleSpeed,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: s.xs,
                            vertical: 2,
                          ),
                          child: Text(
                            speedText,
                            style: t.monoSm.copyWith(
                              fontSize: 11,
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
