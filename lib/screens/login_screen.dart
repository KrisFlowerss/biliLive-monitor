import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/baolive_controller.dart';
import '../services/lan_discovery.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import '../widgets/flush_primitives.dart';

/// Pure-white flush login (`连接服务器`): servers found on the same Wi-Fi
/// (hidden when none), address + 访问密码 with inline errors, one hairline
/// `连接` action, and a `怎么获取 ›` sheet.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.controller,
    this.isSwitching = false,
    this.onCancelSwitch,
  });

  final BaoLiveController controller;
  final bool isSwitching;
  final VoidCallback? onCancelSwitch;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _keyCtrl;
  final FocusNode _hostFocus = FocusNode();
  final FocusNode _keyFocus = FocusNode();

  bool _showKey = false;
  bool _busy = false;
  String? _hostError;
  String? _keyError;
  int _shakeHost = 0;
  int _shakeKey = 0;

  final List<LanServer> _lan = [];
  StreamSubscription<LanServer>? _lanSub;

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController(text: widget.controller.serverHost);
    _keyCtrl = TextEditingController(text: widget.controller.savedPasskey);
    _hostFocus.addListener(() {
      if (!_hostFocus.hasFocus && _hostCtrl.text.trim().isNotEmpty) {
        _hostCtrl.text = BaoLiveApiClient.normalizeHost(_hostCtrl.text);
      }
    });
    _lanSub = LanDiscovery.scan().listen((s) {
      if (mounted) setState(() => _lan.add(s));
    });
  }

  @override
  void dispose() {
    _lanSub?.cancel();
    _hostCtrl.dispose();
    _keyCtrl.dispose();
    _hostFocus.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  bool get _canConnect =>
      !_busy &&
      _hostCtrl.text.trim().isNotEmpty &&
      _keyCtrl.text.trim().isNotEmpty;

  String _shortHostError(String msg) {
    if (msg.contains('网页')) return '这是网页端，地址后加 /api 或改用 18010';
    if (msg.contains('拒绝')) return '端口拒绝连接，服务没监听或没放行';
    if (msg.contains('不可达')) return '网络不可达，查公网 IP 与端口转发';
    if (msg.contains('TLS') || msg.contains('证书')) return 'TLS 证书校验失败';
    if (msg.contains('格式')) return '地址格式不对';
    if (msg.contains('超时') || msg.contains('无法连接')) return '连不上服务器';
    return msg;
  }

  Future<void> _connect() async {
    if (!_canConnect) return;
    FocusScope.of(context).unfocus();
    _hostCtrl.text = BaoLiveApiClient.normalizeHost(_hostCtrl.text);
    setState(() {
      _busy = true;
      _hostError = null;
      _keyError = null;
    });
    try {
      final res = await widget.controller.connectAndLogin(
        host: _hostCtrl.text,
        key: _keyCtrl.text,
      );
      if (!mounted) return;
      // The client may have resolved a custom port; show what really connected.
      _hostCtrl.text = res.normalizedHost;
      widget.onCancelSwitch?.call();
    } on ApiAuthException {
      if (!mounted) return;
      setState(() {
        _keyError = '密码不对';
        _shakeKey++;
      });
    } on ApiEndpointException catch (e) {
      if (!mounted) return;
      setState(() {
        _hostError = _shortHostError(e.message);
        _shakeHost++;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pickLan(LanServer s) {
    setState(() {
      _hostCtrl.text = s.url;
      _hostError = null;
    });
    _keyFocus.requestFocus();
  }

  void _openHelp() {
    showFlushBottomSheet<void>(
      context: context,
      builder: (ctx) => const _HelpSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final picked = BaoLiveApiClient.normalizeHost(_hostCtrl.text);

    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(26, 16, 26, 22),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 38).clamp(0, 9999),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.isSwitching)
                        Align(
                          alignment: Alignment.centerRight,
                          child: GestureDetector(
                            onTap: widget.onCancelSwitch,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(
                                '返回',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: t.ink2,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 18),
                      const BareDuotoneIcon(BareIconKind.brandMark, size: 36),
                      const SizedBox(height: 16),
                      Text(
                        widget.isSwitching ? '切换服务器' : '连接服务器',
                        style: TextStyle(
                          fontSize: 22.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: t.ink1,
                        ),
                      ),

                      // Servers on the same Wi-Fi: only shown when found.
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        alignment: Alignment.topLeft,
                        child: _lan.isEmpty
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(top: 26),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '局域网',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: t.ink3,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    for (var i = 0; i < _lan.length; i++)
                                      _LanRow(
                                        server: _lan[i],
                                        first: i == 0,
                                        picked: picked == _lan[i].url,
                                        onTap: () => _pickLan(_lan[i]),
                                      ),
                                  ],
                                ),
                              ),
                      ),

                      SizedBox(height: _lan.isEmpty ? 32 : 14),

                      _Shake(
                        key: ValueKey('host$_shakeHost'),
                        enabled: _shakeHost > 0,
                        child: FlushUnderlineField(
                          label: widget.isSwitching ? '新服务器地址' : '服务器地址',
                          controller: _hostCtrl,
                          focusNode: _hostFocus,
                          hintText: '192.168.1.10',
                          keyboardType: TextInputType.url,
                          errorText: _hostError,
                          ghostSuffix: BaoLiveApiClient.portHintFor(
                            _hostCtrl.text,
                          ),
                          onChanged: (_) => setState(() => _hostError = null),
                          onSubmitted: (_) => _keyFocus.requestFocus(),
                          leading: const BareDuotoneIcon(
                            BareIconKind.server,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Shake(
                        key: ValueKey('key$_shakeKey'),
                        enabled: _shakeKey > 0,
                        child: FlushUnderlineField(
                          label: '访问密码',
                          controller: _keyCtrl,
                          focusNode: _keyFocus,
                          hintText: '',
                          obscureText: !_showKey,
                          errorText: _keyError,
                          onChanged: (_) => setState(() => _keyError = null),
                          onSubmitted: (_) => _connect(),
                          leading: const BareDuotoneIcon(
                            BareIconKind.key,
                            size: 18,
                          ),
                          trailing: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _showKey = !_showKey),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                _showKey
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 17,
                                color: t.ink3,
                              ),
                            ),
                          ),
                        ),
                      ),

                      Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openHelp,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              '怎么获取 ›',
                              style: TextStyle(fontSize: 12.5, color: t.ink3),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),
                      _ConnectAction(
                        enabled: _canConnect,
                        busy: _busy,
                        onTap: _connect,
                      ),

                      const Spacer(),
                      const SizedBox(height: 28),

                      if (widget.isSwitching &&
                          widget.controller.isAuthenticated)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Center(
                            child: GestureDetector(
                              onTap: () async {
                                await widget.controller.logout();
                                widget.onCancelSwitch?.call();
                              },
                              child: Text(
                                '退出登录',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: t.red,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LanRow extends StatelessWidget {
  const _LanRow({
    required this.server,
    required this.first,
    required this.picked,
    required this.onTap,
  });

  final LanServer server;
  final bool first;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            top: first ? BorderSide(color: t.line) : BorderSide.none,
            bottom: BorderSide(color: t.line),
          ),
        ),
        child: Row(
          children: [
            StatusDot(color: t.emerald),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                server.host,
                style: numStyle(
                  TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: picked ? t.navActive : t.ink1,
                  ),
                ),
              ),
            ),
            if (server.version != null) ...[
              Text(
                server.version!.startsWith('v')
                    ? server.version!
                    : 'v${server.version}',
                style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
              ),
              const SizedBox(width: 8),
            ],
            Text('›', style: TextStyle(fontSize: 14, color: t.ink3)),
          ],
        ),
      ),
    );
  }
}

class _ConnectAction extends StatelessWidget {
  const _ConnectAction({
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Container(
        width: double.infinity,
        height: 54,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: t.line),
            bottom: BorderSide(color: t.line),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              busy ? '连接中…' : '连接',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: enabled || busy
                    ? t.navActive
                    : t.ink3.withValues(alpha: 0.6),
              ),
            ),
            if (busy)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  minHeight: 1.5,
                  color: t.navActive,
                  backgroundColor: Colors.transparent,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Plays one short horizontal shake when (re)built with [enabled].
class _Shake extends StatelessWidget {
  const _Shake({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 360),
      builder: (context, v, child) => Transform.translate(
        offset: Offset(math.sin(v * math.pi * 4) * 5 * (1 - v), 0),
        child: child,
      ),
      child: child,
    );
  }
}

class _HelpSheet extends StatelessWidget {
  const _HelpSheet();

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final keyStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: t.ink1,
    );
    final valStyle = TextStyle(fontSize: 13, height: 1.7, color: t.ink2);
    final codeStyle = TextStyle(
      fontSize: 12.5,
      fontFamily: 'monospace',
      color: t.ink1,
    );

    Widget section(
      BareIconKind icon,
      String title,
      List<InlineSpan> body, {
      bool border = true,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: border
              ? Border(bottom: BorderSide(color: t.line))
              : const Border(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BareDuotoneIcon(icon, size: 16),
                const SizedBox(width: 8),
                Text(title, style: keyStyle),
              ],
            ),
            const SizedBox(height: 8),
            Text.rich(TextSpan(style: valStyle, children: body)),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '怎么获取',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: t.ink1,
            ),
          ),
          const SizedBox(height: 4),
          section(BareIconKind.server, '服务器地址', [
            const TextSpan(text: '运行 biliLive-tools 的电脑或服务器的 IP，端口默认 '),
            TextSpan(text: '18010', style: codeStyle),
            const TextSpan(text: '\n例如 '),
            TextSpan(text: '192.168.1.10:18010', style: codeStyle),
            const TextSpan(text: '\n改过端口要写全，例如 '),
            TextSpan(text: '192.168.1.10:13000', style: codeStyle),
            const TextSpan(text: '\n服务端 host 必须是 '),
            TextSpan(text: '0.0.0.0', style: codeStyle),
            const TextSpan(text: ' 手机才连得上'),
          ]),
          section(BareIconKind.key, '访问密码', [
            const TextSpan(text: '就是打开 biliLive-tools 网页版时要输的那个\nDocker 部署：'),
            TextSpan(text: 'BILILIVE_TOOLS_PASSKEY', style: codeStyle),
            const TextSpan(text: ' 的值'),
          ], border: false),
          InkWell(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              height: 50,
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: t.line)),
              ),
              alignment: Alignment.center,
              child: Text(
                '知道了',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: t.navActive,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
