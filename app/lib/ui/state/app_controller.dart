import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/audio/audio.dart';
import '../../core/models/models.dart';
import '../../core/network/network.dart';
import '../../core/rtc/rtc.dart';
import '../../core/sync/sync.dart';
import '../../platform/platform_services.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// Central reactive UI coordinator for `ridhotasa` v1.1.0.
/// Uses granular [ValueNotifier]s so high-frequency state (call timer, audio VU,
/// telemetry, PiP mode) NEVER triggers full-screen or video renderer rebuilds.
class AppController extends ChangeNotifier {
  AppController({
    required this.themeController,
    required this.platform,
    SessionStore? sessionStore,
    String initialServerUrl = kDefaultServerUrl,
    this.previewMode = false,
  }) : sessionStore = sessionStore ?? SessionStore() {
    api = ApiClient(
      baseUrl: initialServerUrl,
      onTokensRefreshed: _handleTokensRefreshed,
      onSessionExpired: _handleSessionExpired,
    );
    ws = WsClient(apiClient: api);
    audioMixer = DualAudioMixer();
    rtc = RtcEngine(
      wsClient: ws,
      apiClient: api,
      audioMixer: audioMixer,
      audioRoutePort: platform.audioRoutePort,
      callForegroundService: platform.callServicePort,
      screenShareService: platform.screenShareServicePort,
    );
    watchSync = WatchSyncEngine(wsClient: ws, audioMixer: audioMixer);

    _wsSub = ws.events.listen(_handleWsEvent);
    _rtcStateSubListener = _onRtcStateChanged;
    rtc.state.addListener(_rtcStateSubListener);
    _nativeCallSub = platform.callBridge.events.listen(_handleNativeCallEvent);
  }

  /// Offline preview constructor for widget tests & visual audits (zero network I/O).
  factory AppController.preview({
    ThemeController? themeController,
    bool inRoom = false,
    bool sleepMode = false,
    bool updateAvailable = false,
    bool techInspectorUnlocked = false,
    bool camOn = false,
    bool remoteCameraActive = false,
    bool remoteScreenActive = false,
  }) {
    final tc = themeController ?? ThemeController();
    final ctrl = AppController(
      themeController: tc,
      platform: PlatformServices(),
      previewMode: true,
    );
    ctrl._hydrated = true;
    ctrl._selfUser = const UserProfile(
      id: 1,
      username: 'ridho',
      displayName: 'Ridho',
      role: 'admin',
      statusPreset: 'online',
      statusText: 'Siap ngobrol nih',
      isOnline: true,
      lastSeenAt: 1735280000000,
    );
    ctrl._partnerUser = const UserProfile(
      id: 2,
      username: 'tasa',
      displayName: 'Tasa',
      role: 'partner',
      statusPreset: 'nobar',
      statusText: 'Yuk tonton bareng!',
      isOnline: true,
      lastSeenAt: 1735280000000,
    );
    ctrl._channels = const <Channel>[
      Channel(
        id: 'obrolan',
        slug: 'obrolan',
        name: 'obrolan',
        kind: 'chat',
        icon: 'chat_bubble',
        isSystem: true,
        position: 0,
        createdAt: 1735280000000,
      ),
      Channel(
        id: 'watchlist',
        slug: 'watchlist',
        name: 'watchlist',
        kind: 'watchlist',
        icon: 'movie',
        isSystem: true,
        position: 1,
        createdAt: 1735280000000,
      ),
      Channel(
        id: 'memori',
        slug: 'memori',
        name: 'memori',
        kind: 'memories',
        icon: 'photo_album',
        isSystem: true,
        position: 2,
        createdAt: 1735280000000,
      ),
    ];
    ctrl._activeChannelId = 'obrolan';
    ctrl._messagesByChannel['obrolan'] = const <Message>[
      Message(
        id: 1,
        channelId: 'obrolan',
        senderId: 2,
        kind: 'text',
        body: 'Malem ini jadi nobar Spirited Away ya?',
        isPinned: true,
        reactions: <ReactionSummary>[
          ReactionSummary(emoji: '\u2764\uFE0F', userIds: <int>[1, 2]),
        ],
        createdAt: 1735280000000,
      ),
      Message(
        id: 2,
        channelId: 'obrolan',
        senderId: 1,
        kind: 'text',
        body: 'Jadi dong! Aku udah siapin ruangnya nih.',
        isPinned: false,
        reactions: <ReactionSummary>[],
        createdAt: 1735280060000,
      ),
    ];
    ctrl._memoryAlbums = const <MemoryAlbum>[
      MemoryAlbum(
        id: 1,
        title: 'Liburan Bandung',
        itemCount: 2,
        createdBy: 1,
        createdAt: 1735280000000,
        updatedAt: 1735280000000,
      ),
    ];
    ctrl._watchlist = const <WatchlistItem>[
      WatchlistItem(
        id: 1,
        title: 'Spirited Away',
        sourceKind: 'youtube',
        sourceUrl: 'https://www.youtube.com/watch?v=ByXuk9QqQkk',
        status: 'to_watch',
        addedBy: 2,
        note: 'Nobar weekend ini bareng popcorn!',
        createdAt: 1735280000000,
        updatedAt: 1735280000000,
      ),
    ];
    ctrl._checklist = const <ChecklistItem>[
      ChecklistItem(
        id: 1,
        title: 'Makan ramen bareng pas ketemu nanti',
        isDone: false,
        createdBy: 2,
        updatedAt: 1735280000000,
      ),
    ];
    ctrl._widgetSnapshot = WidgetSnapshotResponse(
      partner: ctrl._partnerUser!,
      inVoiceRoom: inRoom,
      pinnedNote: 'Jangan lupa minum air putih ya sayang',
      pinnedNoteBy: 2,
      dayCount: 412,
      nextMeetupLabel: 'Ketemu bulan depan',
      updatedAt: 1735280000000,
    );
    ctrl.techInspectorUnlocked.value = techInspectorUnlocked;
    if (inRoom) {
      ctrl.rtc.state.value = RtcCallState(
        phase: RtcConnectionPhase.connected,
        inRoom: true,
        camOn: camOn,
        remoteCameraActive: remoteCameraActive,
        remoteScreenActive: remoteScreenActive,
        sleepMode: sleepMode,
        partnerInRoom: true,
      );
      ctrl.callDurationSeconds.value = 142;
      if (sleepMode) {
        tc.enterSleepTheme();
      }
    }
    if (updateAvailable) {
      ctrl.previewUpdateNotifier.value = const UpdateProgress(
        stage: UpdateStage.available,
        release: ReleaseInfo(
          updateAvailable: true,
          id: 'rel_preview',
          platform: 'android',
          version: '1.2.0',
          versionCode: 3,
          releaseNotes:
              'Nobar YouTube makin sinkron dan suara mode tidur lebih jernih.',
          fileName: 'ridhotasa-1.2.0.apk',
          sizeBytes: 14500000,
        ),
      );
    }
    return ctrl;
  }

  final ThemeController themeController;
  final PlatformServices platform;
  final SessionStore sessionStore;
  final bool previewMode;

  late final ApiClient api;
  late final WsClient ws;
  late final DualAudioMixer audioMixer;
  late final RtcEngine rtc;
  late final WatchSyncEngine watchSync;

  // Isolated leaf notifiers (never trigger full tree rebuilds)
  final ValueNotifier<int> callDurationSeconds = ValueNotifier<int>(0);
  final ValueNotifier<bool> techInspectorUnlocked = ValueNotifier<bool>(false);
  final ValueNotifier<bool> techInspectorOpen = ValueNotifier<bool>(false);
  final ValueNotifier<bool> cinemaMode = ValueNotifier<bool>(false);
  final ValueNotifier<CallIncomingPayload?> incomingCall =
      ValueNotifier<CallIncomingPayload?>(null);
  final ValueNotifier<bool> partnerTyping = ValueNotifier<bool>(false);
  final ValueNotifier<int> unreadInCallChatCount = ValueNotifier<int>(0);
  final ValueNotifier<UpdateProgress> previewUpdateNotifier =
      ValueNotifier<UpdateProgress>(UpdateProgress.initial);

  final StreamController<FloatingReactionEvent> _reactionsController =
      StreamController<FloatingReactionEvent>.broadcast();
  final StreamController<String> _toastController =
      StreamController<String>.broadcast();

  Stream<FloatingReactionEvent> get reactionStream =>
      _reactionsController.stream;
  Stream<String> get toastStream => _toastController.stream;

  ValueListenable<UpdateProgress> get updateProgress =>
      previewMode ? previewUpdateNotifier : platform.updater.progress;

  StreamSubscription<WsEnvelope>? _wsSub;
  StreamSubscription<NativeCallEvent>? _nativeCallSub;
  late final VoidCallback _rtcStateSubListener;
  Timer? _callTimer;
  Timer? _typingClearTimer;
  int _reactionCounter = 0;
  bool _lastPartnerInRoom = false;

  bool _hydrated = false;
  bool _loadingSlots = false;
  bool _authSubmitting = false;
  String? _authError;
  String _serverUrl = kDefaultServerUrl;
  String _appVersionLabel = '1.1.0+2';
  String? _deviceId;

  UserProfile? _selfUser;
  UserProfile? _partnerUser;
  List<UserSlotCard> _slots = const <UserSlotCard>[];
  List<Channel> _channels = const <Channel>[];
  String _activeChannelId = 'obrolan';
  final Map<String, List<Message>> _messagesByChannel =
      <String, List<Message>>{};

  // v1.1.0 Permanent Memories, Albums & Locket History
  List<MemoryAlbum> _memoryAlbums = const <MemoryAlbum>[];
  List<Message> _memories = const <Message>[];
  int? _selectedAlbumId;
  String _memorySort = 'newest';
  List<LocketHistoryItem> _locketHistory = const <LocketHistoryItem>[];

  List<WatchlistItem> _watchlist = const <WatchlistItem>[];
  List<ChecklistItem> _checklist = const <ChecklistItem>[];
  WidgetSnapshotResponse? _widgetSnapshot;

  bool get hydrated => _hydrated;
  bool get isAuthenticated => _selfUser != null && _partnerUser != null;
  bool get loadingSlots => _loadingSlots;
  bool get authSubmitting => _authSubmitting;
  String? get authError => _authError;
  String get serverUrl => _serverUrl;
  String get appVersionLabel => _appVersionLabel;

  UserProfile? get selfUser => _selfUser;
  UserProfile? get partnerUser => _partnerUser;
  List<UserSlotCard> get slots => _slots;
  List<Channel> get channels => _channels;
  String get activeChannelId => _activeChannelId;
  Channel? get activeChannel {
    for (final ch in _channels) {
      if (ch.id == _activeChannelId) return ch;
    }
    return _channels.isNotEmpty ? _channels.first : null;
  }

  List<Message> messagesFor(String channelId) =>
      _messagesByChannel[channelId] ?? const <Message>[];
  List<MemoryAlbum> get memoryAlbums => _memoryAlbums;
  List<Message> get memories => _memories;
  int? get selectedAlbumId => _selectedAlbumId;
  String get memorySort => _memorySort;
  List<LocketHistoryItem> get locketHistory => _locketHistory;
  List<WatchlistItem> get watchlist => _watchlist;
  List<ChecklistItem> get checklist => _checklist;
  WidgetSnapshotResponse? get widgetSnapshot => _widgetSnapshot;

  void clearUnreadInCallChat() {
    unreadInCallChatCount.value = 0;
  }

  Future<void> bootstrap() async {
    if (previewMode) return;
    _appVersionLabel = await platform.updater.getCurrentVersionLabel();
    _serverUrl = await sessionStore.loadServerUrl(fallback: kDefaultServerUrl);
    api.updateBaseUrl(_serverUrl);
    techInspectorUnlocked.value = await sessionStore.isTechInspectorUnlocked();

    final stored = await sessionStore.loadSession();
    if (stored != null) {
      _serverUrl = stored.serverUrl;
      api.updateBaseUrl(_serverUrl);
      api.setTokens(
        accessToken: stored.accessToken,
        refreshToken: stored.refreshToken,
      );
      _deviceId = stored.deviceId;
      _selfUser = stored.user;
      _partnerUser = stored.partner;
      _hydrated = true;
      notifyListeners();
      unawaited(_postLoginSync());
      return;
    }

    _hydrated = true;
    notifyListeners();
    unawaited(refreshAuthSlots(_serverUrl));
  }

  Future<void> refreshAuthSlots(String serverUrl) async {
    _serverUrl = serverUrl.trim();
    api.updateBaseUrl(_serverUrl);
    await sessionStore.saveServerUrl(_serverUrl);
    _loadingSlots = true;
    _authError = null;
    notifyListeners();
    try {
      _slots = await api.getAuthSlots();
    } catch (_) {
      _slots = const <UserSlotCard>[];
    } finally {
      _loadingSlots = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    _serverUrl = serverUrl.trim();
    api.updateBaseUrl(_serverUrl);
    _authSubmitting = true;
    _authError = null;
    notifyListeners();
    try {
      final res = await api.login(
        AuthLoginRequest(
          username: username,
          password: password,
          deviceName: _deviceName(),
          platform: _platformKey(),
          appVersion: _appVersionLabel,
        ),
      );
      await _applyAuthResponse(res);
    } on ApiError catch (e) {
      _authError = e.statusCode == 401 ? AppCopy.loginWrongCreds : e.message;
    } catch (_) {
      _authError = 'Belum bisa terhubung ke server. Cek koneksi internetmu ya.';
    } finally {
      _authSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> pairWithCode({
    required String serverUrl,
    required String code,
  }) async {
    _serverUrl = serverUrl.trim();
    api.updateBaseUrl(_serverUrl);
    _authSubmitting = true;
    _authError = null;
    notifyListeners();
    try {
      final res = await api.pair(
        AuthPairRequest(
          code: code,
          deviceName: _deviceName(),
          platform: _platformKey(),
          appVersion: _appVersionLabel,
        ),
      );
      await _applyAuthResponse(res);
    } on ApiError catch (e) {
      _authError = e.statusCode == 401 || e.statusCode == 404
          ? AppCopy.pairCodeExpired
          : e.message;
    } catch (_) {
      _authError = 'Belum bisa terhubung ke server. Cek koneksi internetmu ya.';
    } finally {
      _authSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> _applyAuthResponse(AuthLoginResponse res) async {
    _deviceId = res.deviceId;
    _selfUser = res.user;
    _partnerUser = res.partner;
    await sessionStore.saveSession(
      StoredSession(
        serverUrl: _serverUrl,
        accessToken: res.accessToken,
        refreshToken: res.refreshToken,
        expiresAt: res.expiresAt,
        deviceId: res.deviceId,
        user: res.user,
        partner: res.partner,
      ),
    );
    notifyListeners();
    unawaited(_postLoginSync());
  }

  Future<void> _postLoginSync() async {
    final self = _selfUser;
    final partner = _partnerUser;
    if (self == null || partner == null) return;

    rtc.configureIdentity(selfUserId: self.id, partnerName: partner.displayName);
    if (_deviceId != null) {
      unawaited(ws.connect(deviceId: _deviceId!));
    }

    unawaited(() async {
      final fcmToken = await platform.pushDoorbell.getDeviceToken();
      if (fcmToken != null && fcmToken.isNotEmpty) {
        try {
          await api.registerFcmToken(fcmToken);
        } catch (_) {}
      }
      if (api.accessToken != null) {
        await platform.homeWidget.saveBackgroundCredentials(
          baseUrl: api.baseUrl,
          accessToken: api.accessToken!,
        );
      }
    }());

    await Future.wait([
      refreshChannels(),
      refreshMemories(),
      refreshLocketHistory(),
      refreshWatchlist(),
      refreshChecklist(),
      refreshWidgetSnapshot(),
      checkForUpdate(silent: true),
    ]);
  }

  Future<void> logout() async {
    await rtc.leaveRoom();
    await ws.disconnect();
    if (!previewMode) {
      try {
        await api.logout();
      } catch (_) {}
      await sessionStore.clearSession();
      await platform.homeWidget.clearBackgroundCredentials();
    }
    _selfUser = null;
    _partnerUser = null;
    _channels = const <Channel>[];
    _messagesByChannel.clear();
    _memoryAlbums = const <MemoryAlbum>[];
    _memories = const <Message>[];
    _locketHistory = const <LocketHistoryItem>[];
    _watchlist = const <WatchlistItem>[];
    _checklist = const <ChecklistItem>[];
    _widgetSnapshot = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Channels, Messages, Permanent Memories & Albums, Locket History & Profile
  // ---------------------------------------------------------------------------

  Future<void> refreshChannels() async {
    if (previewMode) return;
    try {
      _channels = await api.listChannels();
      if (_channels.isNotEmpty &&
          !_channels.any((c) => c.id == _activeChannelId)) {
        _activeChannelId = _channels.first.id;
      }
      notifyListeners();
      if (activeChannel != null) {
        await loadMessages(activeChannel!.id);
      }
    } catch (_) {}
  }

  Future<void> selectChannel(String channelId) async {
    _activeChannelId = channelId;
    notifyListeners();
    await loadMessages(channelId);
  }

  Future<void> createCustomChannel({
    required String name,
    required String kind,
    required String icon,
  }) async {
    if (previewMode) {
      final created = Channel(
        id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
        slug: name.toLowerCase().replaceAll(' ', '-'),
        name: name,
        kind: kind,
        icon: icon,
        isSystem: false,
        position: _channels.length,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      _channels = <Channel>[..._channels, created];
      _activeChannelId = created.id;
      notifyListeners();
      return;
    }
    final created = await api.createChannel(name: name, kind: kind, icon: icon);
    _channels = <Channel>[..._channels, created];
    _activeChannelId = created.id;
    notifyListeners();
  }

  Future<void> renameChannel(
    String channelId, {
    required String name,
    required String icon,
  }) async {
    if (previewMode) {
      _channels = _channels
          .map((c) => c.id == channelId ? c.copyWith(name: name, icon: icon) : c)
          .toList(growable: false);
      notifyListeners();
      return;
    }
    final updated = await api.updateChannel(channelId, name: name, icon: icon);
    _channels = _channels
        .map((c) => c.id == channelId ? updated : c)
        .toList(growable: false);
    notifyListeners();
  }

  Future<void> deleteCustomChannel(Channel channel) async {
    if (channel.isSystem) {
      _emitToast(AppCopy.systemChannelHint);
      return;
    }
    if (!previewMode) {
      await api.deleteChannel(channel.id);
    }
    _channels = _channels.where((c) => c.id != channel.id).toList(growable: false);
    if (_activeChannelId == channel.id && _channels.isNotEmpty) {
      _activeChannelId = _channels.first.id;
    }
    notifyListeners();
  }

  Future<void> loadMessages(String channelId) async {
    if (previewMode) return;
    try {
      final list = await api.listMessages(channelId);
      _messagesByChannel[channelId] = list.reversed.toList(growable: true);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> sendTextMessage(
    String channelId,
    String body, {
    int? replyToId,
  }) async {
    if (previewMode) {
      final list = List<Message>.from(_messagesByChannel[channelId] ?? const []);
      list.add(
        Message(
          id: DateTime.now().millisecondsSinceEpoch,
          channelId: channelId,
          senderId: _selfUser?.id ?? 1,
          replyToId: replyToId,
          kind: 'text',
          body: body,
          isPinned: false,
          reactions: const <ReactionSummary>[],
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      _messagesByChannel[channelId] = list;
      notifyListeners();
      return;
    }
    final sent = await api.sendMessage(
      channelId,
      body: body,
      replyToId: replyToId,
    );
    _upsertMessage(sent);
  }

  Future<void> sendPhotoMessage(
    String channelId,
    File file, {
    String caption = '',
    String kind = 'image',
    int? albumId,
  }) async {
    if (previewMode) return;
    final media = await api.uploadMedia(file);
    final sent = await api.sendMessage(
      channelId,
      body: caption,
      kind: kind,
      mediaId: media.id,
      albumId: albumId,
    );
    _upsertMessage(sent);
  }

  // Permanent `# memori` + Album Collections
  Future<void> refreshMemories() async {
    if (previewMode) return;
    try {
      final results = await Future.wait<dynamic>([
        api.listMemoryAlbums(),
        api.listMemories(albumId: _selectedAlbumId, sort: _memorySort),
      ]);
      _memoryAlbums = results[0] as List<MemoryAlbum>;
      _memories = results[1] as List<Message>;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setMemoryFilter({int? albumId, bool clearAlbum = false}) async {
    _selectedAlbumId = clearAlbum ? null : albumId;
    notifyListeners();
    await refreshMemories();
  }

  Future<void> setMemorySort(String sort) async {
    if (_memorySort == sort) return;
    _memorySort = sort;
    notifyListeners();
    await refreshMemories();
  }

  Future<void> createMemoryAlbum(String title) async {
    if (previewMode) {
      _memoryAlbums = <MemoryAlbum>[
        ..._memoryAlbums,
        MemoryAlbum(
          id: DateTime.now().millisecondsSinceEpoch,
          title: title,
          itemCount: 0,
          createdBy: _selfUser?.id ?? 1,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      ];
      notifyListeners();
      return;
    }
    final created = await api.createMemoryAlbum(title: title);
    _memoryAlbums = <MemoryAlbum>[..._memoryAlbums, created];
    notifyListeners();
  }

  Future<void> deleteMemoryAlbum(int albumId) async {
    if (!previewMode) {
      await api.deleteMemoryAlbum(albumId);
    }
    if (_selectedAlbumId == albumId) {
      _selectedAlbumId = null;
    }
    await refreshMemories();
  }

  Future<void> addPermanentMemory(
    File file,
    String caption, {
    int? albumId,
  }) async {
    if (previewMode) {
      _emitToast(AppCopy.memorySavedPermanent);
      return;
    }
    final media = await api.uploadMedia(file);
    await api.sendMessage(
      'memori',
      body: caption,
      kind: 'moment',
      mediaId: media.id,
      albumId: albumId ?? _selectedAlbumId,
    );
    await refreshMemories();
    _emitToast(AppCopy.memorySavedPermanent);
  }

  Future<void> saveChatPhotoToMemories(Message msg, {int? albumId}) async {
    if (msg.media == null) return;
    if (previewMode) {
      _emitToast(AppCopy.memorySavedPermanent);
      return;
    }
    await api.sendMessage(
      'memori',
      body: msg.body,
      kind: 'moment',
      mediaId: msg.media!.id,
      albumId: albumId,
    );
    await refreshMemories();
    _emitToast(AppCopy.memorySavedPermanent);
  }

  Future<void> moveMemoryToAlbum(int messageId, int? albumId) async {
    if (!previewMode) {
      await api.setMessageAlbum(messageId, albumId);
      await refreshMemories();
    }
  }

  Future<void> refreshLocketHistory() async {
    if (previewMode) return;
    try {
      _locketHistory = await api.listLocketHistory(limit: 50);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> updateMyAvatar(File file) async {
    if (previewMode) return;
    final media = await api.uploadMedia(file);
    final updated = await api.updateProfile(avatarMediaId: media.id);
    _selfUser = updated;
    notifyListeners();
  }

  Future<void> toggleMessageReaction(int messageId, String emoji) async {
    if (previewMode) return;
    final updated = await api.toggleReaction(messageId, emoji);
    for (final entry in _messagesByChannel.entries) {
      final idx = entry.value.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        entry.value[idx] = entry.value[idx].copyWith(reactions: updated);
        notifyListeners();
        break;
      }
    }
  }

  Future<void> togglePinMessage(int messageId) async {
    if (previewMode) return;
    final updated = await api.togglePinMessage(messageId);
    _upsertMessage(updated);
  }

  Future<void> deleteMessage(String channelId, int messageId) async {
    if (!previewMode) {
      await api.deleteMessage(messageId);
    }
    final list = _messagesByChannel[channelId];
    if (list != null) {
      list.removeWhere((m) => m.id == messageId);
      notifyListeners();
    }
  }

  void sendTyping(String channelId, bool isTyping) {
    final uid = _selfUser?.id;
    if (uid == null || previewMode) return;
    ws.sendChatTyping(channelId: channelId, userId: uid, isTyping: isTyping);
  }

  Future<void> refreshWatchlist() async {
    if (previewMode) return;
    try {
      _watchlist = await api.listWatchlist();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> addWatchlistItem({
    required String title,
    required String sourceKind,
    required String sourceUrl,
    required String note,
  }) async {
    if (previewMode) {
      _watchlist = <WatchlistItem>[
        WatchlistItem(
          id: DateTime.now().millisecondsSinceEpoch,
          title: title,
          sourceKind: sourceKind,
          sourceUrl: sourceUrl,
          status: 'to_watch',
          addedBy: _selfUser?.id ?? 1,
          note: note,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        ..._watchlist,
      ];
      notifyListeners();
      return;
    }
    final created = await api.addWatchlistItem(
      title: title,
      sourceKind: sourceKind,
      sourceUrl: sourceUrl,
      note: note,
    );
    _watchlist = <WatchlistItem>[created, ..._watchlist];
    notifyListeners();
  }

  Future<void> updateWatchlistItem(int id, {String? status, int? rating}) async {
    if (previewMode) return;
    final updated = await api.updateWatchlistItem(
      id,
      status: status,
      rating: rating,
    );
    _watchlist = _watchlist
        .map((item) => item.id == id ? updated : item)
        .toList(growable: false);
    notifyListeners();
  }

  Future<void> deleteWatchlistItem(int id) async {
    if (!previewMode) {
      await api.deleteWatchlistItem(id);
    }
    _watchlist = _watchlist.where((i) => i.id != id).toList(growable: false);
    notifyListeners();
  }

  Future<void> refreshChecklist() async {
    if (previewMode) return;
    try {
      _checklist = await api.listChecklist();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> addChecklistItem(String title) async {
    if (previewMode) {
      _checklist = <ChecklistItem>[
        ..._checklist,
        ChecklistItem(
          id: DateTime.now().millisecondsSinceEpoch,
          title: title,
          isDone: false,
          createdBy: _selfUser?.id ?? 1,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      ];
      notifyListeners();
      return;
    }
    final created = await api.addChecklistItem(title);
    _checklist = <ChecklistItem>[..._checklist, created];
    notifyListeners();
  }

  Future<void> toggleChecklistItem(int id, bool isDone) async {
    if (previewMode) {
      _checklist = _checklist
          .map(
            (i) => i.id == id
                ? ChecklistItem(
                    id: i.id,
                    title: i.title,
                    isDone: isDone,
                    createdBy: i.createdBy,
                    updatedAt: i.updatedAt,
                  )
                : i,
          )
          .toList(growable: false);
      notifyListeners();
      return;
    }
    final updated = await api.updateChecklistItem(id, isDone: isDone);
    _checklist = _checklist
        .map((i) => i.id == id ? updated : i)
        .toList(growable: false);
    notifyListeners();
  }

  Future<void> deleteChecklistItem(int id) async {
    if (!previewMode) {
      await api.deleteChecklistItem(id);
    }
    _checklist = _checklist.where((i) => i.id != id).toList(growable: false);
    notifyListeners();
  }

  Future<void> refreshWidgetSnapshot() async {
    if (previewMode) return;
    try {
      final snap = await api.getWidgetSnapshot();
      _applyWidgetSnapshot(snap);
    } catch (_) {}
  }

  Future<void> sendLocketPhoto(File file, String caption) async {
    if (previewMode) {
      _emitToast(
        AppCopy.locketSentToast(_partnerUser?.displayName ?? 'pasanganmu'),
      );
      return;
    }
    final media = await api.uploadMedia(file);
    final snap = await api.sendLocketPhoto(mediaId: media.id, caption: caption);
    _applyWidgetSnapshot(snap);
    await refreshLocketHistory();
    _emitToast(
      AppCopy.locketSentToast(_partnerUser?.displayName ?? 'pasanganmu'),
    );
  }

  Future<void> sendKangen(String message) async {
    _spawnReaction('\u2764\uFE0F', isHeartBurst: true);
    if (!previewMode) {
      unawaited(platform.soundFx.playKangen());
    }
    if (previewMode) {
      _emitToast('Sapaan kangen terkirim.');
      return;
    }
    try {
      await api.sendNudge(message: message);
      _emitToast('Sapaan kangen terkirim.');
    } on ApiError catch (e) {
      if (e.statusCode == 429) {
        _emitToast(AppCopy.kangenRateLimit);
      } else {
        _emitToast(e.message);
      }
    } catch (_) {
      ws.sendNudge(message: message);
    }
  }

  void sendNobarReaction(String emoji) {
    HapticFeedback.selectionClick();
    _spawnReaction(emoji);
    final uid = _selfUser?.id;
    if (uid != null && !previewMode) {
      ws.sendNobarReaction(senderId: uid, emoji: emoji);
    }
  }

  Future<void> updateMyStatus(String preset, String text) async {
    if (previewMode) {
      _selfUser = _selfUser?.copyWith(statusPreset: preset, statusText: text);
      notifyListeners();
      return;
    }
    final updated = await api.updateStatus(
      statusPreset: preset,
      statusText: text,
    );
    _selfUser = updated;
    ws.sendPresenceUpdate(statusPreset: preset, statusText: text);
    notifyListeners();
  }

  Future<PairingCodeResponse?> generatePairingCode() async {
    if (previewMode) {
      return PairingCodeResponse(
        code: 'A7K9M2',
        expiresAt: DateTime.now().millisecondsSinceEpoch + 600000,
      );
    }
    return api.generatePairingCode();
  }

  // ---------------------------------------------------------------------------
  // Ruang Berdua, Sleep Video Call, Sound FX, PiP, Updater & Hidden Inspector
  // ---------------------------------------------------------------------------

  Future<void> joinRuangBerdua({
    String callMode = 'voice',
    bool withCamera = false,
    bool sleepMode = false,
  }) async {
    HapticFeedback.mediumImpact();
    if (previewMode) {
      rtc.state.value = rtc.state.value.copyWith(
        inRoom: true,
        phase: RtcConnectionPhase.connected,
        camOn: withCamera,
        sleepMode: sleepMode,
      );
      if (sleepMode) themeController.enterSleepTheme();
      return;
    }
    final ok = await platform.callBridge.ensureVoiceCallPermissions(
      includeCamera: withCamera,
    );
    if (!ok) {
      _emitToast('Izinkan mikrofon dulu ya biar suaramu terdengar.');
      return;
    }
    await platform.audioRoutes.setCommunicationMode(true);
    await rtc.joinRoom(
      callMode: callMode,
      withCamera: withCamera,
      sleepMode: sleepMode,
    );
    unawaited(platform.soundFx.playRoomJoin());
    if (sleepMode) {
      themeController.enterSleepTheme();
      platform.soundFx.setSleepModeMuted(true);
    }
  }

  Future<void> ringPartner({String callMode = 'voice'}) async {
    await joinRuangBerdua(
      callMode: callMode,
      withCamera: callMode == 'video',
    );
    if (!previewMode) {
      ws.sendCallRing(callMode: callMode);
      unawaited(platform.soundFx.startRingOutgoing());
    }
    _emitToast(AppCopy.outgoingRing(_partnerUser?.displayName ?? 'pasanganmu'));
  }

  Future<void> acceptIncomingCall({bool withCamera = false}) async {
    final ring = incomingCall.value;
    incomingCall.value = null;
    unawaited(platform.soundFx.stopRinging());
    await platform.callBridge.dismissIncomingCallNotification();
    if (ring != null && !previewMode) {
      ws.sendCallAccept(callId: ring.callId, camOn: withCamera);
    }
    await joinRuangBerdua(
      callMode: ring?.callMode ?? 'voice',
      withCamera: withCamera,
    );
  }

  Future<void> rejectIncomingCall() async {
    final ring = incomingCall.value;
    incomingCall.value = null;
    unawaited(platform.soundFx.stopRinging());
    await platform.callBridge.dismissIncomingCallNotification();
    if (ring != null && !previewMode) {
      ws.sendCallReject(callId: ring.callId);
    }
  }

  Future<void> toggleMuteWithFx() async {
    HapticFeedback.selectionClick();
    await rtc.toggleMute();
    if (!previewMode) {
      unawaited(platform.soundFx.playMute(rtc.state.value.muted));
    }
  }

  Future<void> leaveRuangBerdua() async {
    HapticFeedback.mediumImpact();
    cinemaMode.value = false;
    themeController.exitSleepTheme();
    platform.soundFx.setSleepModeMuted(false);
    unawaited(platform.soundFx.stopRinging());
    unawaited(platform.pip.setVideoCallActive(false));
    if (previewMode) {
      rtc.state.value = const RtcCallState();
      return;
    }
    unawaited(platform.soundFx.playRoomLeave());
    await rtc.leaveRoom(reason: 'hangup');
    await platform.audioRoutes.setCommunicationMode(false);
  }

  /// Sleep Video Call (v1.1.0): crossfades to true `#000000` OLED theme &
  /// Whisper audio preset WITHOUT forcibly killing the camera!
  Future<void> toggleSleepMode([bool? enabled]) async {
    final next = enabled ?? !rtc.state.value.sleepMode;
    HapticFeedback.selectionClick();
    if (next) {
      themeController.enterSleepTheme();
    } else {
      themeController.exitSleepTheme();
    }
    platform.soundFx.setSleepModeMuted(next);
    if (previewMode) {
      rtc.state.value = rtc.state.value.copyWith(
        sleepMode: next,
        audioPreset: next ? AudioPreset.whisper : AudioPreset.normal,
      );
      return;
    }
    await rtc.setSleepMode(next);
  }

  Future<void> checkForUpdate({bool silent = false}) async {
    if (previewMode) return;
    final info = await platform.updater.checkForUpdate(
      baseUrl: api.baseUrl,
      accessToken: api.accessToken,
    );
    if (!silent && info != null && !info.updateAvailable) {
      _emitToast(AppCopy.upToDateText);
    }
  }

  Future<void> startInAppUpdate() async {
    final release = updateProgress.value.release;
    if (release == null || previewMode) return;
    await platform.updater.downloadAndInstall(
      release: release,
      baseUrl: api.baseUrl,
      accessToken: api.accessToken,
      onBeforeWindowsExit: () async {
        await ws.disconnect();
      },
    );
  }

  Future<void> setTechInspectorUnlocked(bool unlocked) async {
    techInspectorUnlocked.value = unlocked;
    if (!unlocked) {
      setTechInspectorOpen(false);
    }
    if (!previewMode) {
      await sessionStore.setTechInspectorUnlocked(unlocked);
    }
  }

  void setTechInspectorOpen(bool open) {
    if (open && !techInspectorUnlocked.value) {
      techInspectorUnlocked.value = true;
      if (!previewMode) {
        unawaited(sessionStore.setTechInspectorUnlocked(true));
      }
    }
    techInspectorOpen.value = open;
    rtc.setTechInspectorOpen(open);
  }

  void toggleTechInspectorShortcut() {
    setTechInspectorOpen(!techInspectorOpen.value);
  }

  // ---------------------------------------------------------------------------
  // Internal Event Handlers
  // ---------------------------------------------------------------------------

  void _onRtcStateChanged() {
    final call = rtc.state.value;
    if (call.inRoom && _callTimer == null) {
      callDurationSeconds.value = 0;
      _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        callDurationSeconds.value = callDurationSeconds.value + 1;
      });
    } else if (!call.inRoom && _callTimer != null) {
      _callTimer?.cancel();
      _callTimer = null;
      callDurationSeconds.value = 0;
      unreadInCallChatCount.value = 0;
    }

    // Play partner join chime & stop outgoing ring when partner joins
    if (call.partnerInRoom && !_lastPartnerInRoom && call.inRoom) {
      unawaited(platform.soundFx.stopRinging());
      if (!previewMode) {
        unawaited(platform.soundFx.playPartnerJoin());
      }
    }
    _lastPartnerInRoom = call.partnerInRoom;

    // Keep Android System PiP eligibility synced with active video call
    final hasVideo = call.inRoom &&
        (call.camOn ||
            call.remoteCameraActive ||
            call.screenOn ||
            call.remoteScreenActive);
    unawaited(platform.pip.setVideoCallActive(hasVideo));
  }

  void _handleWsEvent(WsEnvelope env) {
    switch (env.type) {
      case WsEventTypes.stateSnapshot:
        final snap = StateSnapshotPayload.fromJson(env.payload);
        _selfUser = snap.self;
        _partnerUser = snap.partner;
        if (snap.activeRing != null) {
          incomingCall.value = snap.activeRing;
        }
        if (snap.widget != null) {
          _applyWidgetSnapshot(snap.widget!);
        }
        notifyListeners();
      case WsEventTypes.presenceChanged:
        final p = PresenceChangedPayload.fromJson(env.payload);
        if (_partnerUser != null && p.userId == _partnerUser!.id) {
          _partnerUser = _partnerUser!.copyWith(
            isOnline: p.isOnline,
            statusPreset: p.statusPreset,
            statusText: p.statusText,
            lastSeenAt: p.lastSeenAt,
            displayName: (env.payload['display_name'] as String?) ??
                _partnerUser!.displayName,
            avatarUrl: env.payload.containsKey('avatar_url')
                ? env.payload['avatar_url'] as String?
                : _partnerUser!.avatarUrl,
          );
          notifyListeners();
        }
      case WsEventTypes.chatMessageCreated:
        final msg = Message.fromJson(env.payload);
        _upsertMessage(msg);
        if (msg.senderId != _selfUser?.id) {
          if (!previewMode) {
            unawaited(platform.soundFx.playMsgPop());
          }
          if (rtc.state.value.inRoom) {
            unreadInCallChatCount.value = unreadInCallChatCount.value + 1;
          }
        }
        if (msg.channelId == 'memori') {
          unawaited(refreshMemories());
        }
      case WsEventTypes.chatMessageUpdated:
        final updated = Message.fromJson(env.payload);
        _upsertMessage(updated);
        if (updated.channelId == 'memori') {
          unawaited(refreshMemories());
        }
      case WsEventTypes.chatMessageDeleted:
        final cid = env.payload['channel_id'] as String?;
        final mid = (env.payload['message_id'] as num?)?.toInt();
        if (cid != null && mid != null) {
          _messagesByChannel[cid]?.removeWhere((m) => m.id == mid);
          notifyListeners();
        }
      case WsEventTypes.chatReactionUpdated:
        final cid = env.payload['channel_id'] as String?;
        final mid = (env.payload['message_id'] as num?)?.toInt();
        final rawReactions =
            env.payload['reactions'] as List<dynamic>? ?? const [];
        if (cid != null && mid != null) {
          final list = _messagesByChannel[cid];
          if (list != null) {
            final idx = list.indexWhere((m) => m.id == mid);
            if (idx != -1) {
              list[idx] = list[idx].copyWith(
                reactions: rawReactions
                    .map(
                      (e) =>
                          ReactionSummary.fromJson(e as Map<String, dynamic>),
                    )
                    .toList(growable: false),
              );
              notifyListeners();
            }
          }
        }
      case WsEventTypes.chatTyping:
        final typing = ChatTypingPayload.fromJson(env.payload);
        if (typing.channelId == _activeChannelId &&
            typing.userId != _selfUser?.id) {
          partnerTyping.value = typing.isTyping;
          _typingClearTimer?.cancel();
          if (typing.isTyping) {
            _typingClearTimer = Timer(const Duration(seconds: 4), () {
              partnerTyping.value = false;
            });
          }
        }
      case WsEventTypes.spaceUpdated:
        final updated = SpaceUpdatedPayload.fromJson(env.payload);
        if (updated.entity == 'channel') unawaited(refreshChannels());
        if (updated.entity == 'watchlist') unawaited(refreshWatchlist());
        if (updated.entity == 'checklist') unawaited(refreshChecklist());
        if (updated.entity == 'couple_meta') {
          unawaited(refreshWidgetSnapshot());
          unawaited(refreshLocketHistory());
        }
        if (updated.entity == 'memory_album' || updated.entity == 'memories') {
          unawaited(refreshMemories());
        }
      case WsEventTypes.widgetUpdated:
        _applyWidgetSnapshot(WidgetSnapshotResponse.fromJson(env.payload));
        unawaited(refreshLocketHistory());
      case WsEventTypes.nudgeReceived:
        final nudge = NudgePayload.fromJson(env.payload);
        _spawnReaction('\u2764\uFE0F', isHeartBurst: true);
        if (nudge.senderId != _selfUser?.id) {
          if (!previewMode) unawaited(platform.soundFx.playKangen());
          _emitToast(
            '${_partnerUser?.displayName ?? "Pasanganmu"}: ${nudge.message}',
          );
        }
      case WsEventTypes.nobarReaction:
        final react = NobarReactionPayload.fromJson(env.payload);
        if (react.senderId != _selfUser?.id) {
          _spawnReaction(react.emoji);
        }
      case WsEventTypes.callIncoming:
        final ring = CallIncomingPayload.fromJson(env.payload);
        incomingCall.value = ring;
        if (!previewMode) unawaited(platform.soundFx.startRingIncoming());
        unawaited(
          platform.callBridge.showIncomingCallNotification(
            callId: ring.callId,
            partnerName: ring.callerName,
            mode: ring.callMode,
          ),
        );
      case WsEventTypes.callEnded:
        incomingCall.value = null;
        unawaited(platform.soundFx.stopRinging());
        unawaited(platform.callBridge.dismissIncomingCallNotification());
    }
  }

  void _handleNativeCallEvent(NativeCallEvent event) {
    switch (event.type) {
      case NativeCallEventType.muteToggle:
        unawaited(toggleMuteWithFx());
      case NativeCallEventType.hangup:
        unawaited(leaveRuangBerdua());
      case NativeCallEventType.acceptCall:
        unawaited(acceptIncomingCall(withCamera: event.mode == 'video'));
      case NativeCallEventType.declineCall:
        unawaited(rejectIncomingCall());
      case NativeCallEventType.openRoom:
        break;
    }
  }

  void _applyWidgetSnapshot(WidgetSnapshotResponse snap) {
    _widgetSnapshot = snap;
    _partnerUser = snap.partner;
    notifyListeners();
    if (!previewMode) {
      unawaited(
        platform.homeWidget.updateSnapshot(
          LdrWidgetSnapshotData.fromContractJson(snap.toJson()),
          baseUrl: api.baseUrl,
          accessToken: api.accessToken,
        ),
      );
    }
  }

  void _upsertMessage(Message msg) {
    final list = _messagesByChannel.putIfAbsent(msg.channelId, () => <Message>[]);
    final idx = list.indexWhere((m) => m.id == msg.id);
    if (idx >= 0) {
      list[idx] = msg;
    } else {
      list.add(msg);
    }
    notifyListeners();
  }

  void _handleTokensRefreshed(AuthLoginResponse refreshed) {
    if (previewMode) return;
    unawaited(
      sessionStore.saveSession(
        StoredSession(
          serverUrl: _serverUrl,
          accessToken: refreshed.accessToken,
          refreshToken: refreshed.refreshToken,
          expiresAt: refreshed.expiresAt,
          deviceId: refreshed.deviceId,
          user: refreshed.user,
          partner: refreshed.partner,
        ),
      ),
    );
  }

  void _handleSessionExpired() {
    unawaited(logout());
  }

  void _spawnReaction(String emoji, {bool isHeartBurst = false}) {
    if (_reactionsController.isClosed) return;
    _reactionsController.add(
      FloatingReactionEvent(
        id: ++_reactionCounter,
        emoji: emoji,
        isHeartBurst: isHeartBurst,
      ),
    );
  }

  void _emitToast(String message) {
    if (_toastController.isClosed) return;
    _toastController.add(message);
  }

  static String _platformKey() {
    if (kIsWeb) return 'other';
    if (defaultTargetPlatform == TargetPlatform.android) return 'android';
    if (defaultTargetPlatform == TargetPlatform.windows) return 'windows';
    return 'other';
  }

  static String _deviceName() {
    if (kIsWeb) return 'Web Browser';
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return 'Windows Desktop';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'Android Phone';
    }
    return defaultTargetPlatform.name;
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    _typingClearTimer?.cancel();
    _wsSub?.cancel();
    _nativeCallSub?.cancel();
    rtc.state.removeListener(_rtcStateSubListener);
    callDurationSeconds.dispose();
    techInspectorUnlocked.dispose();
    techInspectorOpen.dispose();
    cinemaMode.dispose();
    incomingCall.dispose();
    partnerTyping.dispose();
    unreadInCallChatCount.dispose();
    previewUpdateNotifier.dispose();
    _reactionsController.close();
    _toastController.close();
    unawaited(watchSync.dispose());
    unawaited(rtc.dispose());
    audioMixer.dispose();
    unawaited(ws.dispose());
    api.dispose();
    super.dispose();
  }
}
