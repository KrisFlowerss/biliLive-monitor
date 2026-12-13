import 'dart:async';

import 'package:baolive_mobile/main.dart';
import 'package:baolive_mobile/models/baolive_models.dart';
import 'package:baolive_mobile/screens/mine_screen.dart';
import 'package:baolive_mobile/screens/room_detail_screen.dart';
import 'package:baolive_mobile/screens/update_sheet.dart';
import 'package:baolive_mobile/services/api_client.dart';
import 'package:baolive_mobile/services/baolive_controller.dart';
import 'package:baolive_mobile/services/lan_discovery.dart';
import 'package:baolive_mobile/services/native_bridge.dart';
import 'package:baolive_mobile/services/update_service.dart';
import 'package:baolive_mobile/widgets/danmaku_barrage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:baolive_mobile/widgets/room_media.dart';
import 'package:baolive_mobile/widgets/coach_tour.dart';
import 'package:baolive_mobile/theme/flush_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('CoachTour walks steps with 下一步 and skips missing targets', (
    tester,
  ) async {
    final a = GlobalKey();
    final b = GlobalKey();
    final missing = GlobalKey();
    var finished = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: BaoTokens.ofPalette(BaoPaletteId.cloudMulti).toThemeData(),
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  SizedBox(key: a, width: 80, height: 40),
                  const SizedBox(height: 300),
                  SizedBox(key: b, width: 80, height: 40),
                ],
              ),
              CoachTour(
                steps: [
                  CoachStep(target: a, title: 'A步', body: 'a'),
                  CoachStep(target: missing, title: '缺失', body: 'x'),
                  CoachStep(target: b, title: 'B步', body: 'b'),
                ],
                onFinish: () => finished++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('A步'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('缺失'), findsNothing);
    expect(find.text('B步'), findsOneWidget);
    await tester.tap(find.text('完成'));
    expect(finished, 1);
  });

  testWidgets('Home tour waits until the first data load finishes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final c = BaoLiveController();
    await c.init();
    final room = RecorderItem(
      id: '1',
      providerId: 'DouYin',
      channelId: '1',
      ownerName: '主播A',
      roomTitle: '',
      channelUrl: 'https://live.douyin.com/1',
      living: false,
      state: 'idle',
      disableAutoCheck: false,
      tempStopIntervalCheck: false,
      onlyAudio: false,
      sendToWebhook: false,
      liveStartNotification: true,
    );
    c.debugSeed(recorders: const [], loaded: false);
    await tester.pumpWidget(BaoLiveApp(controller: c));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('服务器状态'), findsNothing);

    c.debugSeed(recorders: [room]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('服务器状态'), findsOneWidget);

    // Walk to the room step: it must not be skipped once data is loaded.
    await tester.tap(find.text('下一步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('下一步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('开播自动录制，点开看直播'), findsOneWidget);
  });

  test('hiResImageUrl upgrades platform thumbnail avatars', () {
    expect(
      hiResImageUrl(
        'https://p3.douyinpic.com/aweme/100x100/aweme-avatar/abc.jpeg?from=1',
      ),
      'https://p3.douyinpic.com/aweme/720x720/aweme-avatar/abc.jpeg?from=1',
    );
    expect(
      hiResImageUrl(
        'https://p11.douyinpic.com/img/aweme-avatar/abc~c5_100x100.jpeg',
      ),
      'https://p11.douyinpic.com/img/aweme-avatar/abc~c5_720x720.jpeg',
    );
    expect(
      hiResImageUrl('https://i0.hdslb.com/bfs/face/abc.jpg@100w_100h_1c.webp'),
      'https://i0.hdslb.com/bfs/face/abc.jpg',
    );
    expect(
      hiResImageUrl('https://apic.douyucdn.cn/upload/avatar/abc_middle.jpg'),
      'https://apic.douyucdn.cn/upload/avatar/abc_big.jpg',
    );
    // Already high-res / unknown CDN stays untouched.
    expect(
      hiResImageUrl('https://p3.douyinpic.com/aweme/1080x1080/abc.jpeg'),
      'https://p3.douyinpic.com/aweme/1080x1080/abc.jpeg',
    );
    expect(
      hiResImageUrl('https://example.com/a.png'),
      'https://example.com/a.png',
    );
  });

  test('normalizeHost auto-completes http:// and trims trailing slash', () {
    expect(
      BaoLiveApiClient.normalizeHost('127.0.0.1:18010/'),
      'http://127.0.0.1:18010',
    );
    expect(
      BaoLiveApiClient.normalizeHost('https://live.example.com/'),
      'https://live.example.com',
    );
    expect(
      BaoLiveApiClient.normalizeHost('192.168.1.10'),
      'http://192.168.1.10:18010',
    );
    expect(
      BaoLiveApiClient.normalizeHost('http://live.example.com'),
      'http://live.example.com',
    );
    expect(BaoLiveApiClient.portHintFor('192.168.1.10'), ':18010');
    expect(BaoLiveApiClient.portHintFor('192.168.1.10:8080'), '');
    expect(BaoLiveApiClient.portHintFor('live.example.com'), '');
  });

  test('normalizeHost keeps an explicit custom port such as 13000', () {
    expect(
      BaoLiveApiClient.normalizeHost('192.168.1.10:13000'),
      'http://192.168.1.10:13000',
    );
    expect(
      BaoLiveApiClient.normalizeHost('http://192.168.1.10:13000/'),
      'http://192.168.1.10:13000',
    );
    // Fallback probing targets the custom port when 18010 is dead.
    expect(BaoLiveApiClient.fallbackPorts, contains(13000));
    expect(LanDiscovery.ports, containsAll(<int>[18010, 13000]));
  });

  test('kLiveUrlRegex extracts live URL from platform share text', () {
    const shared =
        '【永雏塔菲的直播间】快来围观 https://live.bilibili.com/22603245?broadcast_type=0 精彩直播';
    final match = kLiveUrlRegex.firstMatch(shared);
    expect(match, isNotNull);
    expect(match!.group(0), contains('live.bilibili.com/22603245'));
  });

  test(
    'QueueTaskItem.groupByPid nests biliUpload parts under parent bili task',
    () {
      final raw = [
        QueueTaskItem.fromJson({
          'taskId': 'parent-1',
          'name': '姿态Zz1tai · 投稿',
          'type': 'bili',
          'status': 'running',
          'progress': 0,
          'duration': 60000,
          'action': ['pause', 'kill'],
        }),
        QueueTaskItem.fromJson({
          'taskId': 'part-1',
          'pid': 'parent-1',
          'name': 'P1',
          'type': 'biliUpload',
          'status': 'completed',
          'progress': 100,
          'duration': 30000,
        }),
        QueueTaskItem.fromJson({
          'taskId': 'part-2',
          'pid': 'parent-1',
          'name': 'P2',
          'type': 'biliUpload',
          'status': 'running',
          'progress': 64,
          'duration': 30000,
        }),
      ];

      final grouped = QueueTaskItem.groupByPid(raw);
      expect(grouped.length, 1);
      expect(grouped.first.children.length, 2);
      expect(grouped.first.effectiveProgress, 82);
      expect(grouped.first.conciseSubtitle, contains('P2/P2'));
    },
  );

  test(
    'DiskSpaceInfo parses native biliLive-tools GB values without double-dividing',
    () {
      final info = DiskSpaceInfo.fromJson({
        'total': 195.8,
        'free': 157.4,
        'used': 38.4,
        'usedPercentage': 19.61,
      });
      expect(info.freeGb, closeTo(157.4, 0.01));
      expect(info.totalGb, closeTo(195.8, 0.01));
      expect(info.estimatedRecordHours, greaterThan(40));
    },
  );

  test('UpdateService.compareVersions handles semantic version ordering', () {
    expect(UpdateService.compareVersions('v1.0.3', '1.0.2'), greaterThan(0));
    expect(UpdateService.compareVersions('1.1.0', '1.0.9'), greaterThan(0));
    expect(UpdateService.compareVersions('v1.0.2', '1.0.2'), 0);
    expect(UpdateService.compareVersions('1.0.1', '1.0.2'), lessThan(0));
  });

  testWidgets('First launch goes straight to LoginScreen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final controller = BaoLiveController();
    await controller.init();

    await tester.pumpWidget(BaoLiveApp(controller: controller));
    await tester.pump();

    expect(controller.onboardingSeen, isFalse);

    expect(find.text('连接服务器'), findsOneWidget);
    expect(find.text('服务器地址'), findsOneWidget);
    expect(find.text('访问密码'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('怎么获取 ›'), findsOneWidget);
    await tester.tap(find.text('怎么获取 ›'));
    await tester.pumpAndSettle();
    expect(find.text('知道了'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    // Enforce strict cardless & zero-capsule design contract
    expect(find.byType(Card), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('RoomDetailScreen switches cleanly between PiP and fullscreen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final controller = BaoLiveController();
    await controller.init();
    final room = RecorderItem(
      id: '1',
      providerId: 'DouYin',
      channelId: '1',
      ownerName: '水弟日常',
      roomTitle: '今晚直播',
      channelUrl: 'https://live.douyin.com/1',
      living: true,
      state: 'recording',
      disableAutoCheck: false,
      tempStopIntervalCheck: false,
      onlyAudio: false,
      sendToWebhook: false,
      liveStartNotification: true,
    );
    controller.debugSeed(recorders: [room]);

    await tester.pumpWidget(
      MaterialApp(
        theme: BaoTokens.ofPalette(BaoPaletteId.cloudMulti).toThemeData(),
        home: RoomDetailScreen(controller: controller, initialRoom: room),
      ),
    );
    await tester.pump();

    // Portrait mode shows header, tabs, and fullscreen button.
    expect(find.text('水弟日常'), findsOneWidget);
    expect(find.text('实时弹幕'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    // Entering fullscreen hides page chrome & shows exit-fullscreen icon.
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    expect(find.text('实时弹幕'), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    // Entering PiP hides all chrome and OSD tags cleanly.
    NativeBridge.instance.pipMode.value = true;
    await tester.pump();
    expect(find.text('水弟日常'), findsNothing);
    expect(find.text('省流听播'), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsNothing);

    // Exiting PiP returns to fullscreen, then exit back to portrait.
    NativeBridge.instance.pipMode.value = false;
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await tester.pump();
    expect(find.text('实时弹幕'), findsOneWidget);

    // Tapping 停止录制 asks for confirmation instead of immediately stopping.
    await tester.tap(find.text('停止录制'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('确定停止录制「水弟日常」？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('确定停止录制「水弟日常」？'), findsNothing);
  });

  testWidgets('MineScreen opens Douyu QR auth sheet when unbound', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final controller = BaoLiveController();
    await controller.init();
    controller.debugSeed(recorders: const [], onboardingSeen: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: BaoTokens.ofPalette(BaoPaletteId.cloudMulti).toThemeData(),
        home: Scaffold(
          body: MineScreen(controller: controller, onOpenServerSwitch: () {}),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('斗鱼直播账号'), findsOneWidget);
    expect(find.text('未绑定 ›'), findsOneWidget);
    await tester.tap(find.text('斗鱼直播账号'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('尚未绑定斗鱼账号'), findsOneWidget);
    expect(find.text('刷新二维码'), findsOneWidget);

    await tester.tap(find.text('关闭').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Notification sheet exposes 主播开播提醒 switch and persists toggles.
    await tester.tap(find.text('通知提醒'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('主播开播提醒'), findsOneWidget);
    expect(controller.liveNotifyEnabled, isTrue);
    await tester.tap(find.text('主播开播提醒'));
    await tester.pump();
    expect(controller.liveNotifyEnabled, isFalse);
  });

  testWidgets(
    'HomeScreen adapts 2x3 monitor tiles cleanly on tall screens without extra sections',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({'baolive.onboarding_seen': true});
      FlutterSecureStorage.setMockInitialValues({});
      final c = BaoLiveController();
      await c.init();
      c.debugSeed(
        onboardingSeen: true,
        recorders: List.generate(
          7,
          (i) => RecorderItem(
            id: 'r$i',
            channelId: '${1000 + i}',
            channelUrl: 'https://live.douyin.com/${1000 + i}',
            providerId: 'DouYin',
            ownerName: '主播$i',
            roomTitle: '',
            living: false,
            state: 'idle',
            disableAutoCheck: false,
            tempStopIntervalCheck: false,
            onlyAudio: false,
            sendToWebhook: false,
            liveStartNotification: true,
          ),
        ),
      );

      await tester.pumpWidget(BaoLiveApp(controller: c));
      await tester.pump();

      expect(find.text('最近任务'), findsNothing);
      expect(find.text('全部 7 路 ›'), findsOneWidget);
      final tiles = tester.widgetList<RoomMonitorTile>(
        find.byType(RoomMonitorTile),
      );
      expect(tiles.length, 6);
      // On a tall 412x915 phone, tiles grow taller than 16:9.5 (~1.68) to fill cleanly.
      expect(tiles.first.aspectRatio, lessThan(1.56));
      expect(tiles.first.aspectRatio, greaterThanOrEqualTo(1.18));
    },
  );

  testWidgets(
    'Auto update prompt pops up after onboarding and remembers cancel per version',
    (tester) async {
      SharedPreferences.setMockInitialValues({'baolive.onboarding_seen': true});
      FlutterSecureStorage.setMockInitialValues({});
      final c = BaoLiveController();
      await c.init();
      c.debugSeed(
        onboardingSeen: true,
        recorders: const [],
        availableUpdate: const AppReleaseInfo(
          version: '1.9.0',
          releaseNotes: '新增自动更新提醒',
          htmlUrl: 'https://github.com/2211739979/biliLive-monitor/releases',
          apkDownloadUrl: 'https://example.com/app.apk',
          apkSizeBytes: 18 * 1024 * 1024,
        ),
      );

      await tester.pumpWidget(BaoLiveApp(controller: c));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('新版本可用'), findsOneWidget);
      expect(find.text('v1.9.0'), findsOneWidget);
      expect(find.text('新增自动更新提醒'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('立即更新'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('v1.9.0'), findsNothing);
      expect(c.dismissedUpdateVersion, '1.9.0');
      expect(c.pendingUpdatePrompt, isNull);
    },
  );

  test(
    'parseReleaseNoteEntries extracts tagged sections and strips Full Changelog URLs',
    () {
      final parsed = parseReleaseNoteEntries('''
### 功能
- 新增滚动弹幕
### 优化
- 后台省电降频
### Bug 修复
- 修复离线状态显示

**Full Changelog**: https://github.com/2211739979/biliLive-monitor/compare/v1.0.6...v1.0.7
''');
      expect(parsed.length, 3);
      expect(parsed[0].tag, '新增');
      expect(parsed[0].text, '新增滚动弹幕');
      expect(parsed[1].tag, '优化');
      expect(parsed[2].tag, '修复');

      final fallback = parseReleaseNoteEntries(
        '**Full Changelog**: https://github.com/2211739979/biliLive-monitor/compare/v1.0.5...v1.0.6',
      );
      expect(fallback.length, 1);
      expect(fallback.first.text, '稳定性与使用体验优化');
    },
  );

  test('DanmuMessage classifies paid gifts separately from super chats', () {
    final gift = DanmuMessage.fromSseJson({
      'type': 'give_gift',
      'name': '小心心',
      'count': 3,
      'price': 0.3,
      'sender': {'name': '观众A'},
    });
    expect(gift.isGift, isTrue);
    expect(gift.badge, '礼物');

    final sc = DanmuMessage.fromSseJson({
      'type': 'super_chat',
      'text': '加油[捂脸]',
      'price': 30,
      'sender': {'name': '观众B'},
    });
    expect(sc.isGift, isFalse);
    expect(sc.badge, 'SC');
    expect(sc.isHighlight, isTrue);
    expect(sc.text, '加油🤦');

    expect(
      convertDanmuEmoticons('我嘞个室友[捂脸][捂脸][笑哭][tv_发呆][未知词]'),
      '我嘞个室友🤦🤦😂😶[未知词]',
    );
  });

  testWidgets(
    'DanmakuBarrageOverlay scrolls live comments cleanly without crashing',
    (tester) async {
      final streamCtrl = StreamController<DanmuMessage>.broadcast();
      addTearDown(streamCtrl.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 300,
              child: DanmakuBarrageOverlay(
                stream: streamCtrl.stream,
                enabled: true,
              ),
            ),
          ),
        ),
      );

      streamCtrl.add(const DanmuMessage(user: '观众', text: '666666'));
      streamCtrl.add(
        const DanmuMessage(user: '[SC ¥30] 观众', text: '好听', isHighlight: true),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 6));

      // Disable overlay and ensure clean teardown
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 300,
              child: DanmakuBarrageOverlay(
                stream: streamCtrl.stream,
                enabled: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DanmakuBarrageOverlay), findsOneWidget);
    },
  );

  testWidgets('HomeScreen shows offline badge when server is unreachable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'baolive.onboarding_seen': true});
    FlutterSecureStorage.setMockInitialValues({});
    final c = BaoLiveController();
    await c.init();
    c.debugSeed(onboardingSeen: true, serverOnline: false, recorders: const []);

    await tester.pumpWidget(BaoLiveApp(controller: c));
    await tester.pump();

    expect(find.text('离线 · 点击重试'), findsOneWidget);
  });

  testWidgets(
    'BaoLiveApp switches cleanly to neutral dark mode and persists appearance',
    (tester) async {
      SharedPreferences.setMockInitialValues({'baolive.onboarding_seen': true});
      FlutterSecureStorage.setMockInitialValues({});
      final c = BaoLiveController();
      await c.init();
      c.debugSeed(onboardingSeen: true, recorders: const []);

      await tester.pumpWidget(BaoLiveApp(controller: c));
      await tester.pump();

      c.setTab(3);
      await tester.pumpAndSettle();

      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();

      expect(c.appearance, BaoAppearanceMode.dark);
      final ctx = tester.element(find.byType(MineScreen));
      final tokens = BaoTokens.of(ctx);
      expect(tokens.isDark, isTrue);
      expect(tokens.headBg, const Color(0xFF0C0C0E));
      expect(tokens.canvas, const Color(0xFF19191B));
      expect(tokens.sheetRim, isNotNull);
      expect(tokens.blue, const Color(0xFF55A7EF));
      expect(tokens.violet, const Color(0xFFAD90ED));
      expect(tokens.emerald, const Color(0xFF40BF93));
      expect(tokens.amber, const Color(0xFFE6B35F));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('baolive.appearance'), 'dark');
    },
  );

  testWidgets(
    'Home appearance button toggles both ways without changing palette',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'baolive.onboarding_seen': true,
        'baolive.appearance': 'light',
        'baolive.palette': 'apricot-multi',
      });
      FlutterSecureStorage.setMockInitialValues({});
      final c = BaoLiveController();
      await c.init();
      c.debugSeed(onboardingSeen: true, recorders: const []);
      await tester.pumpWidget(BaoLiveApp(controller: c));
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('home-appearance-toggle'));
      final prefs = await SharedPreferences.getInstance();
      for (final expected in [
        BaoAppearanceMode.dark,
        BaoAppearanceMode.light,
        BaoAppearanceMode.dark,
      ]) {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(c.appearance, expected);
        expect(prefs.getString('baolive.appearance'), expected.key);
        expect(c.palette, BaoPaletteId.apricotMulti);
      }

      // Follow-system dark should toggle into explicit light, not cycle palettes.
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      c.setAppearance(BaoAppearanceMode.system);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(c.appearance, BaoAppearanceMode.light);
      expect(c.palette, BaoPaletteId.apricotMulti);
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    },
  );

  testWidgets(
    'QueueScreen renders bare line pause/cancel icons and confirms cancel',
    (tester) async {
      SharedPreferences.setMockInitialValues({'baolive.onboarding_seen': true});
      FlutterSecureStorage.setMockInitialValues({});
      final c = BaoLiveController();
      await c.init();
      c.debugSeed(
        onboardingSeen: true,
        recorders: const [],
        tasks: const [
          QueueTaskItem(
            taskId: 't1',
            name: '压制任务:测试弹幕版',
            type: 'ffmpeg',
            status: 'running',
            progress: 23,
            durationMs: 12000,
            actions: ['pause', 'kill'],
            customProgressMsg: '4951k · 1.17x',
          ),
        ],
      );

      await tester.pumpWidget(BaoLiveApp(controller: c));
      await tester.pump();
      c.setTab(2);
      await tester.pumpAndSettle();

      expect(find.byTooltip('暂停'), findsOneWidget);
      expect(find.byTooltip('中止'), findsOneWidget);

      await tester.tap(find.byTooltip('中止'));
      await tester.pumpAndSettle();
      expect(find.text('确定中止该任务？'), findsOneWidget);
    },
  );
}
