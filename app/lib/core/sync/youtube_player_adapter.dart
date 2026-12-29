/// YouTube Watch-Sync adapter powered by `flutter_inappwebview` (Android WebView
/// + Windows WebView2) backed by a tiny local loopback HTTP server (`127.0.0.1`)
/// serving the official YouTube IFrame Player API so `origin`/`Referer` never
/// trigger YouTube Error 153.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'watch_sync_adapter.dart';

class YouTubePlayerAdapter implements WatchSyncPlayerAdapter {
  YouTubePlayerAdapter();

  final ValueNotifier<WatchSyncPlaybackSnapshot> _playback =
      ValueNotifier<WatchSyncPlaybackSnapshot>(const WatchSyncPlaybackSnapshot());

  HttpServer? _loopbackServer;
  InAppWebViewController? _webController;
  String? _pendingVideoId;
  int _pendingStartSeconds = 0;
  double _lastVolumePercent = 85.0;
  bool _disposed = false;

  @override
  bool get supportsContinuousRate => false;

  @override
  bool get supportsVolumeBoost => false;

  @override
  ValueListenable<WatchSyncPlaybackSnapshot> get playback => _playback;

  @override
  void Function(int positionMs)? onUserPlay;

  @override
  void Function(int positionMs)? onUserPause;

  @override
  void Function(int positionMs)? onUserSeek;

  @override
  void Function(bool buffering, int positionMs)? onBufferingChanged;

  @override
  void Function(int durationMs)? onDurationKnown;

  /// Starts local loopback HTTP server and returns the URL to load in
  /// `InAppWebView(initialUrlRequest: URLRequest(url: WebUri(url)))`.
  Future<String> startLoopbackHost({required String videoId}) async {
    _pendingVideoId = videoId;
    if (_loopbackServer == null) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _loopbackServer = server;
      server.listen((request) async {
        final vid = request.uri.queryParameters['v'] ?? _pendingVideoId ?? '';
        final origin = 'http://127.0.0.1:${server.port}';
        request.response.headers.contentType = ContentType.html;
        request.response.write(_buildPlayerHtml(videoId: vid, origin: origin));
        await request.response.close();
      });
    }
    final port = _loopbackServer!.port;
    return 'http://127.0.0.1:$port/yt?v=${Uri.encodeQueryComponent(videoId)}';
  }

  /// Bind from `InAppWebView.onWebViewCreated`.
  void attachWebViewController(InAppWebViewController controller) {
    _webController = controller;
    controller.addJavaScriptHandler(
      handlerName: 'ridhotasaYtEvent',
      callback: (args) {
        if (args.isEmpty) return null;
        _handleJsEvent(args.first);
        return null;
      },
    );
  }

  Future<void> loadVideo(String videoId, {int startMs = 0}) async {
    _pendingVideoId = videoId;
    _pendingStartSeconds = (startMs / 1000).floor();
    final ctrl = _webController;
    if (ctrl == null) return;
    await ctrl.evaluateJavascript(
      source:
          'window.rtLoadVideo(${jsonEncode(videoId)}, $_pendingStartSeconds);',
    );
  }

  @override
  Future<void> play() async {
    final ctrl = _webController;
    if (ctrl == null || _disposed) return;
    await ctrl.evaluateJavascript(source: 'window.rtPlay();');
  }

  @override
  Future<void> pause() async {
    final ctrl = _webController;
    if (ctrl == null || _disposed) return;
    await ctrl.evaluateJavascript(source: 'window.rtPause();');
  }

  @override
  Future<void> seekTo(int positionMs) async {
    final ctrl = _webController;
    if (ctrl == null || _disposed) return;
    // Never seek while YouTube player is actively buffering (prevents reload loops).
    if (_playback.value.isBuffering) return;
    final sec = (positionMs.clamp(0, 86400000) / 1000.0).toStringAsFixed(3);
    // Always pass allowSeekAhead = true so YouTube doesn't flush/reload buffered ranges.
    await ctrl.evaluateJavascript(source: 'window.rtSeek($sec, true);');
    _playback.value = _playback.value.copyWith(positionMs: positionMs);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    // Official YouTube IFrame API supports discrete rates only (0.25..2.0 in 0.25 steps).
    final ctrl = _webController;
    if (ctrl == null || _disposed) return;
    final quantized = ((rate * 4).round() / 4.0).clamp(0.25, 2.0);
    await ctrl.evaluateJavascript(source: 'window.rtSetRate($quantized);');
    _playback.value = _playback.value.copyWith(playbackRate: quantized);
  }

  @override
  Future<void> setVolumePercent(double percent) async {
    _lastVolumePercent = percent.clamp(0.0, 100.0);
    final ctrl = _webController;
    if (ctrl == null || _disposed) return;
    final intVol = _lastVolumePercent.round();
    await ctrl.evaluateJavascript(source: 'window.rtSetVolume($intVol);');
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _webController = null;
    final server = _loopbackServer;
    _loopbackServer = null;
    try {
      await server?.close(force: true);
    } catch (_) {}
    _playback.dispose();
  }

  void _handleJsEvent(dynamic raw) {
    if (_disposed) return;
    final Map<String, dynamic> event;
    if (raw is Map) {
      event = raw.map((k, v) => MapEntry(k.toString(), v));
    } else if (raw is String) {
      try {
        event = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
    } else {
      return;
    }

    final kind = event['kind']?.toString() ?? '';
    final posMs = ((event['posSec'] as num?)?.toDouble() ?? 0.0) * 1000.0;
    final durMs = ((event['durSec'] as num?)?.toDouble() ?? 0.0) * 1000.0;
    final posInt = posMs.round();
    final durInt = durMs.round();

    if (durInt > 0 && durInt != _playback.value.durationMs) {
      _playback.value = _playback.value.copyWith(durationMs: durInt);
      onDurationKnown?.call(durInt);
    }

    switch (kind) {
      case 'ready':
        _playback.value = _playback.value.copyWith(isReady: true);
        unawaited(setVolumePercent(_lastVolumePercent));
      case 'state':
        final ytState = (event['state'] as num?)?.toInt() ?? -1;
        // YT.PlayerState: 1=PLAYING, 2=PAUSED, 3=BUFFERING, 0=ENDED
        final isPlaying = ytState == 1;
        final isBuffering = ytState == 3;
        final prev = _playback.value;
        _playback.value = prev.copyWith(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          positionMs: posInt,
        );
        if (isBuffering != prev.isBuffering) {
          onBufferingChanged?.call(isBuffering, posInt);
        }
        if (isPlaying && !prev.isPlaying) {
          onUserPlay?.call(posInt);
        } else if (ytState == 2 && prev.isPlaying) {
          onUserPause?.call(posInt);
        }
      case 'tick':
        final prev = _playback.value;
        final jump = (posInt - prev.positionMs).abs();
        _playback.value = prev.copyWith(positionMs: posInt);
        if (prev.isReady && jump > 2200) {
          onUserSeek?.call(posInt);
        }
      default:
        break;
    }
  }

  static String _buildPlayerHtml({
    required String videoId,
    required String origin,
  }) {
    final safeVid = jsonEncode(videoId);
    final safeOrigin = jsonEncode(origin);
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no" />
<style>
  html, body, #player { margin: 0; padding: 0; width: 100%; height: 100%; background: #141210; overflow: hidden; }
</style>
</head>
<body>
<div id="player"></div>
<script>
  var player = null;
  var tickTimer = null;
  function emit(obj) {
    if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
      window.flutter_inappwebview.callHandler('ridhotasaYtEvent', obj);
    }
  }
  function onYouTubeIframeAPIReady() {
    player = new YT.Player('player', {
      width: '100%',
      height: '100%',
      videoId: $safeVid,
      playerVars: {
        autoplay: 0,
        controls: 1,
        playsinline: 1,
        rel: 0,
        modestbranding: 1,
        enablejsapi: 1,
        origin: $safeOrigin
      },
      events: {
        onReady: function() {
          emit({ kind: 'ready', posSec: player.getCurrentTime() || 0, durSec: player.getDuration() || 0 });
          if (tickTimer) clearInterval(tickTimer);
          tickTimer = setInterval(function() {
            if (!player || typeof player.getCurrentTime !== 'function') return;
            emit({ kind: 'tick', posSec: player.getCurrentTime() || 0, durSec: player.getDuration() || 0 });
          }, 500);
        },
        onStateChange: function(e) {
          emit({ kind: 'state', state: e.data, posSec: player.getCurrentTime() || 0, durSec: player.getDuration() || 0 });
        }
      }
    });
  }
  window.rtLoadVideo = function(vid, startSec) {
    if (player && player.cueVideoById) player.cueVideoById({ videoId: vid, startSeconds: startSec || 0 });
  };
  window.rtPlay = function() { if (player && player.playVideo) player.playVideo(); };
  window.rtPause = function() { if (player && player.pauseVideo) player.pauseVideo(); };
  window.rtSeek = function(sec, allowAhead) { if (player && player.seekTo) player.seekTo(sec, allowAhead !== false); };
  window.rtSetRate = function(r) { if (player && player.setPlaybackRate) player.setPlaybackRate(r); };
  window.rtSetVolume = function(v) { if (player && player.setVolume) player.setVolume(v); };
</script>
<script src="https://www.youtube.com/iframe_api"></script>
</body>
</html>
''';
  }
}
