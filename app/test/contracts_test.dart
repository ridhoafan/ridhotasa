import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/core/models/models.dart';

/// Golden Contract Fixture verification for Dart models.
///
/// Every JSON file in `../contracts/examples/*.json` MUST parse into the
/// corresponding `app/lib/core/models/` class and round-trip (`fromJson` ->
/// `toJson`) to a semantically identical JSON map.
void main() {
  final fixturesDir = Directory('../contracts/examples');

  Map<String, dynamic> loadFixture(String fileName) {
    final file = File('${fixturesDir.path}/$fileName');
    expect(file.existsSync(), isTrue, reason: 'Missing golden fixture $fileName');
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }

  final cases = <String, Map<String, dynamic> Function(Map<String, dynamic>)>{
    // REST fixtures
    'rest_auth_login_response.json': (j) =>
        AuthLoginResponse.fromJson(j).toJson(),
    'rest_channels_list_response.json': (j) =>
        ChannelsListResponse.fromJson(j).toJson(),
    'rest_message_response.json': (j) => Message.fromJson(j).toJson(),
    'rest_release_latest_response.json': (j) =>
        ReleaseLatestResponse.fromJson(j).toJson(),
    'rest_rtc_ice_config_response.json': (j) =>
        RtcIceConfigResponse.fromJson(j).toJson(),
    'rest_widget_snapshot_response.json': (j) =>
        WidgetSnapshotResponse.fromJson(j).toJson(),

    // WS envelope fixtures (envelope + typed payload round-trip)
    'ws_call_incoming.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.callIncoming);
      final body = CallIncomingPayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_nudge_received.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.nudgeReceived);
      final body = NudgePayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_room_state.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.roomState);
      final body = RoomStatePayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_rtc_description.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.rtcDescription);
      final body = RtcDescriptionPayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_rtc_ice_candidate.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.rtcIceCandidate);
      final body = RtcIceCandidatePayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_rtc_track_meta.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.rtcTrackMeta);
      final body = RtcTrackMetaPayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_state_snapshot.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.stateSnapshot);
      final body = StateSnapshotPayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_sync_state.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.syncState);
      final body = SyncStatePayload.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
    'ws_telemetry_server_stats.json': (j) {
      final env = WsEnvelope.fromJson(j);
      expect(env.v, 1);
      expect(env.type, WsEventTypes.telemetryServerStats);
      final body = ServerTelemetryStats.fromJson(env.payload);
      return WsEnvelope(
        v: env.v,
        type: env.type,
        id: env.id,
        ts: env.ts,
        payload: body.toJson(),
      ).toJson();
    },
  };

  test('All 15 locked golden fixture files are covered', () {
    expect(fixturesDir.existsSync(), isTrue);
    final onDisk = fixturesDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.uri.pathSegments.last)
        .toList()
      ..sort();
    final covered = cases.keys.toList()..sort();
    expect(onDisk.length, 15);
    expect(covered, equals(onDisk));
  });

  for (final entry in cases.entries) {
    test('Golden fixture round-trip: ${entry.key}', () {
      final raw = loadFixture(entry.key);
      final roundTripped = entry.value(raw);
      expect(roundTripped, equals(raw));
    });
  }
}
