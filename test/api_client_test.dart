import 'dart:io';

import 'package:baolive_mobile/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // This suite talks to a real loopback fixture instead of the stubbed
  // HttpClient that flutter_test installs, so drop the override up front.
  HttpOverrides.global = null;

  test('testConnection falls back to the /api reverse-proxy prefix', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      final isWebPage = req.uri.path == '/common/version';
      req.response
        ..statusCode = 200
        ..headers.contentType = isWebPage ? ContentType.html : ContentType.json
        ..write(isWebPage ? '<!DOCTYPE html><div id="app"></div>' : '"1.2.3"');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final host = 'http://127.0.0.1:${server.port}';
    final res = await BaoLiveApiClient()
        .testConnection(hostInput: host, keyInput: 'pass');

    expect(res.version, '1.2.3');
    expect(res.normalizedHost, '$host/api');
  });

  test('testConnection keeps the typed address when it is a real API', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      req.response
        ..statusCode = 200
        ..write('"2.0.0"');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final host = 'http://127.0.0.1:${server.port}';
    final res = await BaoLiveApiClient()
        .testConnection(hostInput: host, keyInput: 'pass');

    expect(res.version, '2.0.0');
    expect(res.normalizedHost, host);
  });

  test('testConnection reports 401 as an auth failure', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest req) async {
      req.response.statusCode = 401;
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    expect(
      () => BaoLiveApiClient().testConnection(
        hostInput: 'http://127.0.0.1:${server.port}',
        keyInput: 'wrong',
      ),
      throwsA(isA<ApiAuthException>()),
    );
  });
}
