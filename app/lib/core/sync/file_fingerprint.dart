/// Instant local video fingerprinting (<5ms even on multi-GB `.mkv` files)
/// and YouTube URL/ID extraction helpers.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../models/models.dart';

/// Computes `quick_hash = SHA-256(first 64KB + last 64KB + utf8(fileSizeBytes))`
/// to verify both partners loaded the same local movie without reading GBs.
Future<SyncFileMeta> computeLocalFileFingerprint(
  String filePath, {
  int durationMs = 0,
}) async {
  const chunkSize = 64 * 1024;
  final file = File(filePath);
  final stat = await file.stat();
  final sizeBytes = stat.size;
  final name = file.uri.pathSegments.isNotEmpty
      ? file.uri.pathSegments.last
      : filePath.split(Platform.pathSeparator).last;

  final raf = await file.open(mode: FileMode.read);
  try {
    final firstLen = sizeBytes < chunkSize ? sizeBytes : chunkSize;
    final firstBytes =
        firstLen > 0 ? await raf.read(firstLen) : Uint8List(0);

    Uint8List lastBytes = Uint8List(0);
    if (sizeBytes > chunkSize) {
      final tailOffset = sizeBytes - chunkSize;
      await raf.setPosition(tailOffset);
      lastBytes = await raf.read(chunkSize);
    }

    final sizeBytesUtf8 = utf8.encode('$sizeBytes');
    final combined = BytesBuilder(copy: false)
      ..add(firstBytes)
      ..add(lastBytes)
      ..add(sizeBytesUtf8);

    final quickHash = sha256.convert(combined.toBytes()).toString();
    return SyncFileMeta(
      name: name,
      durationMs: durationMs,
      sizeBytes: sizeBytes,
      quickHash: quickHash,
    );
  } finally {
    await raf.close();
  }
}

/// Extracts an 11-character YouTube video ID from standard URLs, shorts,
/// `youtu.be`, embed links, or a raw ID. Returns `null` if unrecognized.
String? extractYouTubeVideoId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  final rawIdRe = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  if (rawIdRe.hasMatch(trimmed)) {
    return trimmed;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) {
    final retryUri = Uri.tryParse('https://$trimmed');
    if (retryUri == null) return null;
    return _extractFromUri(retryUri, rawIdRe);
  }
  return _extractFromUri(uri, rawIdRe);
}

String? _extractFromUri(Uri uri, RegExp rawIdRe) {
  final host = uri.host.toLowerCase();
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
    return rawIdRe.hasMatch(seg) ? seg : null;
  }
  if (host.contains('youtube.com') || host.contains('youtube-nocookie.com')) {
    final v = uri.queryParameters['v'];
    if (v != null && rawIdRe.hasMatch(v)) return v;

    if (uri.pathSegments.length >= 2) {
      final first = uri.pathSegments[0];
      final second = uri.pathSegments[1];
      if ((first == 'embed' || first == 'shorts' || first == 'live' || first == 'v') &&
          rawIdRe.hasMatch(second)) {
        return second;
      }
    }
  }
  return null;
}
