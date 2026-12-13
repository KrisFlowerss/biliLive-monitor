import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/baolive_models.dart';

class ApiAuthException implements Exception {
  const ApiAuthException([this.message = '访问密码不对或已失效']);
  final String message;
  @override
  String toString() => message;
}

class ApiEndpointException implements Exception {
  const ApiEndpointException(this.message, {this.retryable = false});
  final String message;

  /// True for transport-level failures (closed port, timeout, wrong service
  /// type) where probing another port may still reach the same backend.
  final bool retryable;

  @override
  String toString() => message;
}

class VersionCheckResult {
  const VersionCheckResult({
    required this.version,
    required this.latencyMs,
    required this.normalizedHost,
  });

  final String version;
  final int latencyMs;
  final String normalizedHost;
}

/// Pure Dart REST client speaking 100% native `renmu123/biliLive-tools` `:18010` protocol.
class BaoLiveApiClient {
  BaoLiveApiClient({this.onUnauthorized});

  final void Function()? onUnauthorized;

  String _baseUrl = '';
  String _passkey = '';
  final HttpClient _http = _newClient();

  /// Shorter connect budget for the alternate endpoints tried after the
  /// user-typed one fails, so a wrong guess does not stall the login page.
  final HttpClient _probeClient = _newClient(
    connectTimeout: const Duration(milliseconds: 2500),
  );

  /// Stock `biliLive-tools` HTTP API port.
  static const int defaultPort = 18010;

  /// Ports probed when the default one refuses the connection, so a backend
  /// moved to a custom port still works from a bare-IP address.
  static const List<int> fallbackPorts = [13000];

  /// Self-hosted servers are often published on a public IP behind a reverse
  /// proxy with a self-signed certificate. The address is always typed by the
  /// user, so an untrusted chain must not block a WAN login.
  static HttpClient _newClient({Duration? connectTimeout}) {
    final client = HttpClient()
      ..connectionTimeout = connectTimeout ?? const Duration(seconds: 8);
    client.badCertificateCallback = (_, _, _) => true;
    return client;
  }

  String get baseUrl => _baseUrl;
  String get passkey => _passkey;
  bool get isConfigured => _baseUrl.isNotEmpty && _passkey.isNotEmpty;

  void configure({required String baseUrl, required String passkey}) {
    _baseUrl = normalizeHost(baseUrl);
    _passkey = passkey.trim();
  }

  static String normalizeHost(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'http://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    // Bare IPv4 without a port: biliLive-tools listens on 18010 by default.
    // An explicit port (e.g. `:13000`) is always kept as typed.
    final m = RegExp(r'^http://(\d{1,3}(?:\.\d{1,3}){3})(/.*)?$').firstMatch(s);
    if (m != null) {
      s = 'http://${m.group(1)}:$defaultPort${m.group(2) ?? ''}';
    }
    return s;
  }

  /// Grey hint shown after what the user typed (":18010" for a bare IPv4).
  static String portHintFor(String raw) {
    final t = raw.trim();
    if (t.startsWith('https://')) return '';
    final s = t.replaceFirst('http://', '');
    return RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(s)
        ? ':$defaultPort'
        : '';
  }

  /// Exact replica of `Login/index.vue` `commonApi.versionTest(api, key)`,
  /// plus fallbacks for custom ports, scheme and the `/api` reverse-proxy
  /// prefix used by the bundled fullstack image.
  Future<VersionCheckResult> testConnection({
    required String hostInput,
    required String keyInput,
  }) async {
    final normalized = normalizeHost(hostInput);
    final key = keyInput.trim();
    if (normalized.isEmpty || key.isEmpty) {
      throw const ApiEndpointException('请填写地址和访问密码');
    }

    final uri = Uri.tryParse('$normalized/common/version');
    if (uri == null || !uri.hasAuthority) {
      throw const ApiEndpointException('服务器地址格式有误');
    }

    // Order: what the user typed (with and without `/api`), then the other
    // scheme / alternate ports, each also tried with the `/api` prefix.
    final bases = <String>[
      normalized,
      for (final alt in _alternateUris(uri)) _label(alt),
    ];

    ApiEndpointException? firstError;
    for (var i = 0; i < bases.length; i++) {
      for (final suffix in const ['', '/api']) {
        final base = '${bases[i]}$suffix';
        final candidate = Uri.tryParse('$base/common/version');
        if (candidate == null || !candidate.hasAuthority) continue;
        try {
          return await _probeVersion(
            candidate,
            base,
            key,
            client: i == 0 ? null : _probeClient,
            timeout: i == 0
                ? const Duration(seconds: 8)
                : const Duration(milliseconds: 3500),
          );
        } on ApiAuthException {
          // Endpoint confirmed, password wrong: that is the real answer.
          rethrow;
        } on ApiEndpointException catch (e) {
          firstError ??= e;
        } catch (_) {
          // Transport noise on one candidate must not abort the sweep.
        }
      }
    }

    throw ApiEndpointException(
      '${firstError?.message ?? '无法连接服务器'}；http/https、13000 与 /api 前缀均已尝试',
    );
  }

  Future<VersionCheckResult> _probeVersion(
    Uri uri,
    String normalized,
    String key, {
    HttpClient? client,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final http = client ?? _http;
    final sw = Stopwatch()..start();
    try {
      final req = await http.getUrl(uri);
      req.headers.set('Authorization', key);
      req.headers.set('Accept', 'application/json, text/plain, */*');
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      sw.stop();

      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const ApiAuthException('访问密码不对');
      }
      if (body.contains('id="app"') || body.contains('<!DOCTYPE html')) {
        throw const ApiEndpointException(
          '这个端口是网页端：网页端后面加 /api，或改用 API 端口 18010',
          retryable: true,
        );
      }
      if (res.statusCode == 404) {
        throw const ApiEndpointException(
          '没有 /common/version 接口，这个地址不是 biliLive-tools API',
          retryable: true,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiEndpointException('服务器返回异常 (${res.statusCode})');
      }

      var ver = body.trim();
      if (ver.startsWith('"') && ver.endsWith('"') && ver.length >= 2) {
        ver = ver.substring(1, ver.length - 1);
      }
      return VersionCheckResult(
        version: ver.isEmpty ? 'unknown' : ver,
        latencyMs: sw.elapsedMilliseconds.clamp(1, 9999),
        normalizedHost: normalized,
      );
    } on ApiAuthException {
      rethrow;
    } on ApiEndpointException {
      rethrow;
    } on TimeoutException {
      throw const ApiEndpointException('连接超时', retryable: true);
    } on HandshakeException {
      throw const ApiEndpointException('TLS 握手失败（证书不被信任）', retryable: true);
    } on SocketException catch (e) {
      final detail = (e.osError?.message ?? e.message).toLowerCase();
      final refused = detail.contains('refused') || detail.contains('拒绝');
      throw ApiEndpointException(
        refused
            ? '端口拒绝连接（服务端 host 需 0.0.0.0，公网还要端口映射与放行）'
            : '网络不可达（检查公网 IP、端口转发、云安全组）',
        retryable: true,
      );
    } catch (_) {
      throw const ApiEndpointException('无法连接服务器', retryable: true);
    }
  }

  /// Every endpoint worth trying when the typed one fails at transport level:
  /// the other scheme on the same port, the same scheme on [fallbackPorts],
  /// then both together (a WAN reverse proxy may only listen on one of them).
  static List<Uri> _alternateUris(Uri uri) {
    final port = uri.hasPort ? uri.port : defaultPort;
    final otherScheme = uri.scheme == 'https' ? 'http' : 'https';
    final seen = <String>{};
    final out = <Uri>[];
    void add(Uri candidate) {
      if (seen.add(candidate.toString())) out.add(candidate);
    }

    add(uri.replace(scheme: otherScheme));
    for (final p in fallbackPorts) {
      if (p == port) continue;
      add(uri.replace(port: p));
    }
    for (final p in fallbackPorts) {
      if (p == port) continue;
      add(uri.replace(scheme: otherScheme, port: p));
    }
    return out;
  }

  static String _label(Uri uri) => '${uri.scheme}://${uri.host}:${uri.port}';

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? jsonBody,
    bool suppressAuthRedirect = false,
  }) async {
    if (_baseUrl.isEmpty) {
      throw const ApiEndpointException('未配置服务器地址');
    }
    var uri = Uri.parse('$_baseUrl$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    final req = await _http.openUrl(method, uri);
    if (_passkey.isNotEmpty) {
      req.headers.set('Authorization', _passkey);
    }
    req.headers.set('Accept', 'application/json, text/plain, */*');

    if (jsonBody != null) {
      final encoded = utf8.encode(jsonEncode(jsonBody));
      req.headers.contentType = ContentType.json;
      req.contentLength = encoded.length;
      req.add(encoded);
    }

    final res = await req.close().timeout(const Duration(seconds: 12));
    final text = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));

    if (res.statusCode == 401 || res.statusCode == 403) {
      if (!suppressAuthRedirect) onUnauthorized?.call();
      throw const ApiAuthException();
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiEndpointException(
        text.isNotEmpty && text.length < 120
            ? text
            : '请求失败 (${res.statusCode})',
      );
    }
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return text.trim();
    }
  }

  // ---------------------------------------------------------------------------
  // Common & Health Endpoints
  // ---------------------------------------------------------------------------

  Future<(String, int)> pingVersion() async {
    final sw = Stopwatch()..start();
    final data = await _request('GET', '/common/version');
    sw.stop();
    return (data?.toString() ?? '', sw.elapsedMilliseconds.clamp(1, 9999));
  }

  Future<DiskSpaceInfo?> getDiskSpace() async {
    final data = await _request('GET', '/common/diskSpace');
    if (data is Map<String, dynamic>) {
      return DiskSpaceInfo.fromJson(data);
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> testWebhook() async {
    final data = await _request('POST', '/common/testWebhook');
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  Future<void> handleWebhook(List<String> ids) async {
    await _request(
      'POST',
      '/common/handleWebhook',
      jsonBody: {
        'data': ids.map((id) => {'id': id}).toList(),
      },
    );
  }

  Future<String?> whyUploadFailed(String roomId) async {
    final data = await _request(
      'GET',
      '/common/whyUploadFailed',
      query: {'roomId': roomId},
    );
    if (data == null) return null;
    if (data is Map) {
      return (data['reason'] ?? data['message'] ?? data.toString()).toString();
    }
    final s = data.toString().trim();
    return s.isEmpty ? null : s;
  }

  // ---------------------------------------------------------------------------
  // Recorder Endpoints (`/recorder/*` wraps response in `{ payload: ... }`)
  // ---------------------------------------------------------------------------

  dynamic _unwrapPayload(dynamic raw) {
    if (raw is Map<String, dynamic> && raw.containsKey('payload')) {
      return raw['payload'];
    }
    return raw;
  }

  Future<List<RecorderItem>> getRecorders({bool fetchLiveInfo = false}) async {
    final raw = await _request(
      'GET',
      '/recorder/list',
      query: {'page': '1', 'pageSize': '100'},
    );
    final payload = _unwrapPayload(raw);
    List<dynamic> list = const [];
    if (payload is Map<String, dynamic> && payload['data'] is List) {
      list = payload['data'] as List<dynamic>;
    } else if (payload is List) {
      list = payload;
    }
    final items = list
        .whereType<Map<String, dynamic>>()
        .map(RecorderItem.fromJson)
        .toList();

    // `/recorder/manager/live-info` is NOT cached on biliLive-tools: each call
    // hits upstream Douyin/Bilibili APIs for every room. Only invoke it on
    // initial load or explicit manual refresh, never in the 12s background loop.
    if (fetchLiveInfo && items.isNotEmpty) {
      try {
        final liveRaw = await _request(
          'POST',
          '/recorder/manager/live-info',
          jsonBody: {
            'ids': items.map((e) => e.id).toList(),
            'forceRequest': false,
          },
        );
        final livePayload = _unwrapPayload(liveRaw);
        if (livePayload is List) {
          final byChannel = <String, Map<String, dynamic>>{};
          for (final entry in livePayload.whereType<Map<String, dynamic>>()) {
            final cid = entry['channelId']?.toString() ?? '';
            if (cid.isNotEmpty) byChannel[cid] = entry;
          }
          return items.map((r) {
            final info = byChannel[r.channelId];
            if (info == null) return r;
            final owner = (info['owner'] ?? '').toString().trim();
            final title = (info['title'] ?? '').toString().trim();
            final living = info['living'] == true;
            final rawAvatar = (info['avatar'] ?? '').toString().trim();
            final rawCover = (info['cover'] ?? '').toString().trim();
            return r.copyWith(
              ownerName: (r.ownerName.startsWith('直播间 ') && owner.isNotEmpty)
                  ? owner
                  : null,
              roomTitle: r.roomTitle.isEmpty && title.isNotEmpty ? title : null,
              living: r.living || living,
              avatarUrl: rawAvatar.startsWith('http') ? rawAvatar : null,
              coverUrl: rawCover.startsWith('http') ? rawCover : null,
            );
          }).toList();
        }
      } catch (_) {}
    }
    return items;
  }

  Future<Map<String, dynamic>> getRecorderConfig(String id) async {
    final raw = await _request('GET', '/recorder/$id');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return const {};
  }

  Future<void> startRecord(String id) async {
    await _request('POST', '/recorder/$id/start', jsonBody: {'id': id});
  }

  Future<void> stopRecord(String id) async {
    await _request('POST', '/recorder/$id/stop', jsonBody: {'id': id});
  }

  Future<void> updateRecorderSettings({
    required String id,
    bool? autoRecord,
    bool? onlyAudio,
    bool? notifyEnabled,
  }) async {
    final current = Map<String, dynamic>.from(await getRecorderConfig(id));
    current['id'] = id;
    if (autoRecord != null) {
      current['disableAutoCheck'] = !autoRecord;
    }
    if (onlyAudio != null) {
      current['onlyAudio'] = onlyAudio;
    }
    if (notifyEnabled != null) {
      current['liveStartNotification'] = notifyEnabled;
      current['liveEndNotification'] = notifyEnabled;
    }
    await _request('PUT', '/recorder/$id', jsonBody: current);
  }

  Future<String?> getLiveStreamUrl(String id) async {
    final raw = await _request('POST', '/recorder/$id/stream');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) {
      final u = payload['url']?.toString();
      if (u != null && u.isNotEmpty) {
        if (u.startsWith('http://') || u.startsWith('https://')) return u;
        return '$_baseUrl${u.startsWith('/') ? '' : '/'}$u';
      }
    }
    return null;
  }

  Future<ResolvedChannel?> resolveChannel(String url) async {
    final raw = await _request(
      'GET',
      '/recorder/manager/resolve-channel',
      query: {'url': url},
    );
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic> &&
        (payload['channelId']?.toString().isNotEmpty ?? false)) {
      return ResolvedChannel.fromJson(payload, url);
    }
    return null;
  }

  /// Adds a live room using `defaultRecordConfig` from `@biliLive-tools/shared/enum.ts`.
  Future<void> addRecorder({
    required ResolvedChannel channel,
    required bool autoRecord,
    required bool useServerUploadTemplate,
  }) async {
    final body = <String, dynamic>{
      'providerId': channel.providerId,
      'channelId': channel.channelId,
      'remarks': channel.owner,
      'segment': '60',
      'quality': 'highest',
      'disableProvideCommentsWhenRecording': false,
      'saveGiftDanma': false,
      'saveSCDanma': true,
      'saveDanmaStats2DB': false,
      'streamPriorities': <String>[],
      'sourcePriorities': <String>[],
      'disableAutoCheck': !autoRecord,
      'sendToWebhook': useServerUploadTemplate,
      'noGlobalFollowFields': <String>[],
      'saveCover': false,
      'convert2Mp4': false,
      'extra': {'owner': channel.owner},
      'qualityRetry': 0,
      'formatName': 'auto',
      'useM3U8Proxy': false,
      'codecName': 'auto',
      'titleKeywords': '',
      'segmentOnTitleChange': false,
      'liveStartNotification': true,
      'chargeLiveNotification': true,
      'liveEndNotification': false,
      'weight': 10,
      'source': 'auto',
      'videoFormat': 'auto',
      'recorderType': 'ffmpeg',
      'cookie': '',
      'proxy': '',
      'cookieMode': 'all',
      'doubleScreen': true,
      'useServerTimestamp': false,
      'handleTime': [null, null],
      'debugLevel': 'none',
      'api': 'web',
    };
    await _request('POST', '/recorder/add', jsonBody: body);
  }

  Future<void> deleteRecorder(String id) async {
    await _request('DELETE', '/recorder/$id');
  }

  // ---------------------------------------------------------------------------
  // Record History & Server VOD Playback
  // ---------------------------------------------------------------------------

  Future<List<RecordHistoryEntry>> getRecordHistory({
    required String channelId,
    required String providerId,
  }) async {
    final data = await _request(
      'GET',
      '/record-history/list',
      query: {
        'room_id': channelId,
        'platform': providerId,
        'page': '1',
        'pageSize': '20',
      },
    );
    if (data is Map<String, dynamic> && data['data'] is List) {
      return (data['data'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(RecordHistoryEntry.fromJson)
          .toList();
    }
    return const [];
  }

  Future<String?> resolveVodPlayUrl(RecordHistoryEntry entry) async {
    if (entry.videoFilePath != null && entry.videoFilePath!.isNotEmpty) {
      final applied = await _request(
        'POST',
        '/common/applyVideoId',
        jsonBody: {'videoPath': entry.videoFilePath},
      );
      if (applied is Map<String, dynamic>) {
        final vid = applied['videoId']?.toString();
        if (vid != null && vid.isNotEmpty) {
          return '$_baseUrl/common/video/$vid';
        }
      }
    }
    if (entry.id > 0) {
      final info = await _request('GET', '/record-history/file/${entry.id}');
      if (info is Map<String, dynamic>) {
        final fid = info['videoFileId']?.toString();
        if (fid != null && fid.isNotEmpty) {
          return '$_baseUrl/assets/download/$fid';
        }
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Task Queue Endpoints (`/task/*`)
  // ---------------------------------------------------------------------------

  Future<List<QueueTaskItem>> getTasks() async {
    final data = await _request('GET', '/task');
    if (data is Map<String, dynamic> && data['list'] is List) {
      final raw = (data['list'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(QueueTaskItem.fromJson)
          .toList();
      return QueueTaskItem.groupByPid(raw);
    }
    return const [];
  }

  Future<void> pauseTask(String taskId) async {
    await _request('POST', '/task/$taskId/pause');
  }

  Future<void> resumeTask(String taskId) async {
    await _request('POST', '/task/$taskId/resume');
  }

  Future<void> startTask(String taskId) async {
    await _request('POST', '/task/$taskId/start');
  }

  Future<void> restartTask(String taskId) async {
    await _request('POST', '/task/$taskId/restart');
  }

  Future<void> cancelTask(QueueTaskItem item) async {
    if (item.type == 'ffmpeg') {
      await _request('POST', '/task/${item.taskId}/interrupt');
    } else {
      await _request('POST', '/task/${item.taskId}/kill');
    }
  }

  Future<void> removeTasksBatch(List<String> ids) async {
    if (ids.isEmpty) return;
    await _request('POST', '/task/removeBatch', jsonBody: {'ids': ids});
  }

  Future<void> removeTaskFile(String taskId) async {
    await _request('POST', '/task/$taskId/removeFile');
  }

  // ---------------------------------------------------------------------------
  // Platform Accounts & One-Tap / QR Login (`/user/*`, `/bili/*`, `/douyu/*`)
  // ---------------------------------------------------------------------------

  Future<List<PlatformUser>> getBiliUsers() async {
    final data = await _request('GET', '/user/list');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(PlatformUser.fromBiliJson)
          .toList();
    }
    return const [];
  }

  Future<List<PlatformUser>> getDouyuUsers() async {
    try {
      final data = await _request('GET', '/douyu/user/list');
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(PlatformUser.fromDouyuJson)
            .toList();
      }
    } catch (_) {
      // Older server versions without Douyu module return empty list gracefully.
    }
    return const [];
  }

  Future<({String id, String url})> startBiliLogin() async {
    final data = await _request('POST', '/bili/login');
    if (data is Map<String, dynamic>) {
      return (
        id: (data['id'] ?? '').toString(),
        url: (data['url'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('无法获取 B站授权地址');
  }

  Future<({String status, String? failReason, String? message})> pollBiliLogin(
    String id,
  ) async {
    final data = await _request('GET', '/bili/login/poll', query: {'id': id});
    if (data is Map<String, dynamic>) {
      return (
        status: (data['status'] ?? 'scan').toString(),
        failReason: data['failReason']?.toString(),
        message: data['res']?.toString(),
      );
    }
    return (status: 'scan', failReason: null, message: null);
  }

  Future<void> cancelBiliLogin(String id) async {
    if (id.isEmpty) return;
    try {
      await _request('POST', '/bili/login/cancel', jsonBody: {'id': id});
    } catch (_) {}
  }

  Future<void> refreshDouyuUser(int uid) async {
    await _request('POST', '/douyu/user/update_auth', jsonBody: {'uid': uid});
  }

  Future<({String id, String url})> startDouyuLogin() async {
    final data = await _request('POST', '/douyu/login');
    if (data is Map<String, dynamic>) {
      return (
        id: (data['id'] ?? '').toString(),
        url: (data['url'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('无法获取斗鱼扫码地址');
  }

  Future<({String status, String? failReason})> pollDouyuLogin(
    String id,
  ) async {
    final data = await _request('GET', '/douyu/login/poll', query: {'id': id});
    if (data is Map<String, dynamic>) {
      return (
        status: (data['status'] ?? 'scan').toString(),
        failReason: data['failReason']?.toString(),
      );
    }
    return (status: 'scan', failReason: null);
  }

  Future<void> cancelDouyuLogin(String id) async {
    if (id.isEmpty) return;
    try {
      await _request('POST', '/douyu/login/cancel', jsonBody: {'id': id});
    } catch (_) {}
  }

  Future<void> deleteDouyuUser(int uid) async {
    await _request('POST', '/douyu/user/delete', jsonBody: {'uid': uid});
  }

  Uri buildDanmaSseUri(String recorderId) {
    return Uri.parse(
      '$_baseUrl/sse/recorder/danma',
    ).replace(queryParameters: {'auth': _passkey, 'id': recorderId});
  }

  Uri buildRunningTaskSseUri() {
    return Uri.parse(
      '$_baseUrl/sse/task/runningNum',
    ).replace(queryParameters: {'auth': _passkey});
  }
}
