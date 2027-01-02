import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

@immutable
class VoiceNoteRecording {
  const VoiceNoteRecording({
    required this.filePath,
    required this.durationMs,
    required this.mimeType,
    required this.waveform,
  });

  final String filePath;
  final int durationMs;
  final String mimeType;
  final List<double> waveform;
}

/// Cross-platform Voice Note recorder (`.m4a` AAC-LC, 64 kbps mono) with live
/// normalized amplitude stream (`0.0..1.0`) for WhatsApp-style hold-to-record UX.
class VoiceNoteRecorder {
  AudioRecorder? _recorder;
  StreamSubscription<Amplitude>? _ampSub;
  Timer? _elapsedTimer;

  final StreamController<double> _amplitudeController = StreamController<double>.broadcast();
  final ValueNotifier<bool> isRecording = ValueNotifier<bool>(false);
  final ValueNotifier<int> elapsedMs = ValueNotifier<int>(0);

  final List<double> _capturedPeaks = <double>[];
  DateTime? _startedAt;
  String? _currentPath;

  Stream<double> get amplitudeStream => _amplitudeController.stream;

  Future<bool> startRecording() async {
    if (kIsWeb || isRecording.value) return false;

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final status = await Permission.microphone.request();
        if (!status.isGranted) return false;
      }

      _recorder ??= AudioRecorder();
      final permitted = await _recorder!.hasPermission();
      if (!permitted) return false;

      final tempDir = await getTemporaryDirectory();
      final vnDir = Directory('${tempDir.path}${Platform.pathSeparator}voice_notes');
      if (!vnDir.existsSync()) {
        vnDir.createSync(recursive: true);
      }
      final filePath =
          '${vnDir.path}${Platform.pathSeparator}vn_${DateTime.now().millisecondsSinceEpoch}.m4a';

      _capturedPeaks.clear();
      _currentPath = filePath;
      _startedAt = DateTime.now();
      elapsedMs.value = 0;

      await _recorder!.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: filePath,
      );

      isRecording.value = true;

      _ampSub?.cancel();
      _ampSub = _recorder!
          .onAmplitudeChanged(const Duration(milliseconds: 80))
          .listen((amp) {
        // Normalize dBFS (-55..0) into smooth 0.08..1.0 bar height.
        final normalized = ((amp.current + 55.0) / 55.0).clamp(0.08, 1.0);
        _capturedPeaks.add(normalized);
        if (!_amplitudeController.isClosed) {
          _amplitudeController.add(normalized);
        }
      });

      _elapsedTimer?.cancel();
      _elapsedTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        final start = _startedAt;
        if (start != null && isRecording.value) {
          elapsedMs.value = DateTime.now().difference(start).inMilliseconds;
        }
      });

      return true;
    } catch (e) {
      debugPrint('[VoiceNoteRecorder] startRecording failed: $e');
      await _resetState(deleteFile: true);
      return false;
    }
  }

  Future<VoiceNoteRecording?> stopRecording() async {
    if (!isRecording.value) return null;
    final start = _startedAt;
    final durationMs = start != null ? DateTime.now().difference(start).inMilliseconds : 0;
    final peaks = _downsampleWaveform(_capturedPeaks, targetBars: 32);

    try {
      final path = await _recorder?.stop() ?? _currentPath;
      await _resetState(deleteFile: false);

      if (path == null || durationMs < 350) {
        if (path != null) {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        }
        return null;
      }

      final file = File(path);
      if (!file.existsSync() || file.lengthSync() < 256) {
        return null;
      }

      return VoiceNoteRecording(
        filePath: path,
        durationMs: durationMs,
        mimeType: 'audio/mp4',
        waveform: peaks,
      );
    } catch (e) {
      debugPrint('[VoiceNoteRecorder] stopRecording failed: $e');
      await _resetState(deleteFile: true);
      return null;
    }
  }

  Future<void> cancelRecording() async {
    if (!isRecording.value && _currentPath == null) return;
    try {
      await _recorder?.cancel();
    } catch (_) {
      try {
        await _recorder?.stop();
      } catch (_) {}
    }
    await _resetState(deleteFile: true);
  }

  Future<void> _resetState({required bool deleteFile}) async {
    _ampSub?.cancel();
    _ampSub = null;
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    isRecording.value = false;
    elapsedMs.value = 0;
    _startedAt = null;

    if (deleteFile && _currentPath != null) {
      try {
        final f = File(_currentPath!);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    _currentPath = null;
  }

  static List<double> _downsampleWaveform(List<double> samples, {int targetBars = 32}) {
    if (samples.isEmpty) {
      return List<double>.filled(targetBars, 0.25);
    }
    if (samples.length <= targetBars) {
      return List<double>.unmodifiable(samples);
    }
    final out = <double>[];
    final step = samples.length / targetBars;
    for (var i = 0; i < targetBars; i++) {
      final start = (i * step).floor();
      final end = ((i + 1) * step).ceil().clamp(start + 1, samples.length);
      var peak = 0.0;
      for (var j = start; j < end; j++) {
        if (samples[j] > peak) peak = samples[j];
      }
      out.add(peak);
    }
    return List<double>.unmodifiable(out);
  }

  void dispose() {
    _ampSub?.cancel();
    _elapsedTimer?.cancel();
    try {
      _recorder?.dispose();
    } catch (_) {}
    _amplitudeController.close();
    isRecording.dispose();
    elapsedMs.dispose();
  }
}
