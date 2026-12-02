import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

/// ====== শুধু এই জায়গাগুলো বদলালেই চলবে ======
const String kHomeUrl = 'https://mastery.com.bd/';
const String kInternalHost = 'mastery.com.bd';

/// সব ইউজারকে একসাথে নোটিফিকেশন পাঠাতে Firebase Console-এ এই topic ব্যবহার করুন।
const String kPushTopic = 'all';
const Color kOrange = Color(0xFFFF6124);

/// এই সাইটগুলোর লিংকে চাপ দিলে অ্যাপের বাইরে (ঐ অ্যাপে/ব্রাউজারে) খুলবে।
/// বাকি সব লিংক (পেমেন্ট গেটওয়েসহ) অ্যাপের ভেতরেই লোড হবে।
const List<String> kExternalHosts = [
  'facebook.com',
  'fb.com',
  'fb.me',
  'instagram.com',
  'youtube.com',
  'youtu.be',
  'linkedin.com',
  'wa.me',
  'whatsapp.com',
  't.me',
  'twitter.com',
  'x.com',
  'tiktok.com',
  'play.google.com',
  'zoom.us',
  'meet.google.com',
];

/// অ্যাপ বন্ধ/ব্যাকগ্রাউন্ডে থাকলে Android নিজেই নোটিফিকেশন দেখায়; এটি শুধু Firebase চালু রাখে।
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: kOrange,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: kOrange,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  // Firebase পরে চালু হয়, তাই ওয়েবসাইট লোড শুরু হতে দেরি হয় না।
  runApp(const MasteryApp());
}

class MasteryApp extends StatelessWidget {
  const MasteryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mastery',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kOrange),
        scaffoldBackgroundColor: Colors.white,
      ),
      home: const WebShell(),
    );
  }
}

class WebShell extends StatefulWidget {
  const WebShell({super.key});

  @override
  State<WebShell> createState() => _WebShellState();
}

class _WebShellState extends State<WebShell> {
  InAppWebViewController? _controller;
  late final PullToRefreshController _pullToRefresh;
  final AppLinks _appLinks = AppLinks();

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  StreamSubscription<Uri>? _linkSub;
  Timer? _minSplashTimer;
  Timer? _safetyTimer;

  double _progress = 0;
  bool _showSplash = true;
  bool _minSplashDone = false;
  bool _contentReady = false;
  bool _offline = false;
  bool _loadFailed = false;
  bool _pushReady = false;
  bool _pushAsked = false;

  String? _pendingUrl;
  String? _lastOpenedUrl;
  DateTime? _lastOpenedAt;
  DateTime? _lastBackPress;

  @override
  void initState() {
    super.initState();
    _pullToRefresh = PullToRefreshController(
      settings: PullToRefreshSettings(color: kOrange),
      onRefresh: () async {
        await _controller?.reload();
      },
    );

    // Splash কমপক্ষে ০.৭ সেকেন্ড; নেট খুব স্লো হলেও ৭ সেকেন্ডে সরে যাবে।
    _minSplashTimer = Timer(const Duration(milliseconds: 700), () {
      _minSplashDone = true;
      _maybeHideSplash();
    });
    _safetyTimer = Timer(const Duration(seconds: 7), () {
      _contentReady = true;
      _maybeHideSplash();
    });

    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online && _offline) _retry();
    });

    _initDeepLinks();
    _initPush();
  }

  @override
  void dispose() {
    _minSplashTimer?.cancel();
    _safetyTimer?.cancel();
    _connSub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- splash

  void _maybeHideSplash() {
    if (!mounted || !_showSplash) return;
    if (_minSplashDone && (_contentReady || _offline)) {
      SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
        statusBarColor: Colors.white,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ));
      setState(() => _showSplash = false);
      // প্রথম স্ক্রিন দেখানোর পর নোটিফিকেশন পারমিশন চাওয়া হবে।
      Future.delayed(const Duration(seconds: 2), _askPushPermission);
    }
  }

  // ------------------------------------------------------------------ push

  Future<void> _initPush() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(_openFromMessage);
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _openFromMessage(initial);
      _pushReady = true;
      if (!_showSplash) _askPushPermission();
    } catch (_) {
      // Firebase কনফিগার করা না থাকলে অ্যাপ স্বাভাবিকভাবেই চলবে, শুধু push বন্ধ থাকবে।
      _pushReady = false;
    }
  }

  Future<void> _askPushPermission() async {
    if (!_pushReady || _pushAsked) return;
    _pushAsked = true;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      await fm.subscribeToTopic(kPushTopic);
    } catch (_) {}
  }

  void _onForegroundMessage(RemoteMessage m) {
    if (!mounted) return;
    final title = m.notification?.title ?? m.data['title']?.toString() ?? '';
    final body = m.notification?.body ?? m.data['body']?.toString() ?? '';
    if (title.isEmpty && body.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: kOrange,
        duration: const Duration(seconds: 7),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty)
              Text(
                title,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700),
              ),
            if (body.isNotEmpty)
              Text(body, style: const TextStyle(color: Colors.white)),
          ],
        ),
        action: SnackBarAction(
          label: 'খুলুন',
          textColor: Colors.white,
          onPressed: () => _openFromMessage(m),
        ),
      ));
  }

  void _openFromMessage(RemoteMessage m) {
    final url = m.data['url']?.toString();
    if (url != null && url.isNotEmpty) _openUrl(url);
  }

  // ------------------------------------------------------------ deep links

  Future<void> _initDeepLinks() async {
    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) _openUrl(initial.toString());
      _linkSub = _appLinks.uriLinkStream.listen((uri) => _openUrl(uri.toString()));
    } catch (_) {}
  }

  bool _isInternal(Uri u) {
    final h = u.host.toLowerCase();
    return (u.scheme == 'https' || u.scheme == 'http') &&
        (h == kInternalHost || h.endsWith('.$kInternalHost'));
  }

  /// শুধু mastery.com.bd-র লিংক অ্যাপের ভেতরে খুলবে।
  void _openUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !_isInternal(uri)) return;
    final target = uri.replace(scheme: 'https').toString();
    final now = DateTime.now();
    if (target == _lastOpenedUrl &&
        _lastOpenedAt != null &&
        now.difference(_lastOpenedAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastOpenedUrl = target;
    _lastOpenedAt = now;
    final c = _controller;
    if (c == null) {
      _pendingUrl = target;
      return;
    }
    c.loadUrl(urlRequest: URLRequest(url: WebUri(target)));
  }

  // ------------------------------------------------------------ navigation

  bool _isExternalHost(String host) {
    final h = host.toLowerCase();
    return kExternalHosts.any((d) => h == d || h.endsWith('.$d'));
  }

  Future<void> _launchExternal(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      // কোনো অ্যাপ না পেলে কিছু করবে না
    }
  }

  Future<void> _handleBack() async {
    final c = _controller;
    if (c != null && await c.canGoBack()) {
      await c.goBack();
      return;
    }
    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('বের হতে আবার Back চাপুন'),
          duration: Duration(seconds: 2),
        ));
      return;
    }
    SystemNavigator.pop();
  }

  void _retry() {
    if (!mounted) return;
    setState(() {
      _offline = false;
      _loadFailed = false;
      _progress = 0;
    });
    _controller?.reload();
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            SafeArea(
              child: Stack(
                children: [
                  InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(kHomeUrl)),
                    pullToRefreshController: _pullToRefresh,
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      databaseEnabled: true,
                      cacheEnabled: true,
                      cacheMode: CacheMode.LOAD_DEFAULT,
                      thirdPartyCookiesEnabled: true,
                      useShouldOverrideUrlLoading: true,
                      useOnDownloadStart: true,
                      useHybridComposition: true,
                      hardwareAcceleration: true,
                      safeBrowsingEnabled: false,
                      disableDefaultErrorPage: true,
                      mediaPlaybackRequiresUserGesture: false,
                      allowsInlineMediaPlayback: true,
                      javaScriptCanOpenWindowsAutomatically: true,
                      supportMultipleWindows: false,
                      supportZoom: false,
                      builtInZoomControls: false,
                      displayZoomControls: false,
                      textZoom: 100,
                      verticalScrollBarEnabled: false,
                      horizontalScrollBarEnabled: false,
                      overScrollMode: OverScrollMode.NEVER,
                      allowFileAccess: true,
                      allowContentAccess: true,
                      transparentBackground: false,
                    ),
                    onWebViewCreated: (c) {
                      _controller = c;
                      final pending = _pendingUrl;
                      if (pending != null) {
                        _pendingUrl = null;
                        c.loadUrl(urlRequest: URLRequest(url: WebUri(pending)));
                      }
                    },
                    onLoadStart: (c, url) {
                      _loadFailed = false;
                      if (mounted) setState(() => _progress = 0.05);
                    },
                    onProgressChanged: (c, p) {
                      if (!mounted) return;
                      setState(() => _progress = p / 100);
                      if (p >= 70 && !_contentReady && !_loadFailed) {
                        _contentReady = true;
                        _maybeHideSplash();
                      }
                      if (p == 100) _pullToRefresh.endRefreshing();
                    },
                    onLoadStop: (c, url) {
                      _pullToRefresh.endRefreshing();
                      if (!_loadFailed) {
                        if (_offline && mounted) setState(() => _offline = false);
                        _contentReady = true;
                        _maybeHideSplash();
                      }
                    },
                    onReceivedError: (c, request, error) {
                      _pullToRefresh.endRefreshing();
                      if (request.isForMainFrame ?? false) {
                        _loadFailed = true;
                        if (!mounted) return;
                        setState(() => _offline = true);
                        _maybeHideSplash();
                      }
                    },
                    shouldOverrideUrlLoading: (c, action) async {
                      if (action.isForMainFrame == false) {
                        return NavigationActionPolicy.ALLOW;
                      }
                      final uri = action.request.url;
                      if (uri == null) return NavigationActionPolicy.ALLOW;
                      final scheme = uri.scheme.toLowerCase();

                      if (scheme == 'http' || scheme == 'https') {
                        if (uri.host == kInternalHost ||
                            uri.host.endsWith('.$kInternalHost')) {
                          return NavigationActionPolicy.ALLOW;
                        }
                        if (_isExternalHost(uri.host)) {
                          await _launchExternal(uri.toString());
                          return NavigationActionPolicy.CANCEL;
                        }
                        // পেমেন্ট গেটওয়ে ইত্যাদি অন্য ডোমেইন: অ্যাপের ভেতরেই লোড হবে
                        return NavigationActionPolicy.ALLOW;
                      }

                      if (scheme == 'about' ||
                          scheme == 'blob' ||
                          scheme == 'data' ||
                          scheme == 'javascript' ||
                          scheme == 'file') {
                        return NavigationActionPolicy.ALLOW;
                      }

                      // tel:, mailto:, sms:, whatsapp:, intent: ইত্যাদি
                      await _launchExternal(uri.toString());
                      return NavigationActionPolicy.CANCEL;
                    },
                    onDownloadStartRequest: (c, req) async {
                      await _launchExternal(req.url.toString());
                    },
                  ),

                  // Progress bar
                  if (_progress > 0 && _progress < 1)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        value: _progress,
                        minHeight: 3,
                        color: kOrange,
                        backgroundColor: Colors.transparent,
                      ),
                    ),

                  // Offline / error screen
                  if (_offline) _OfflineView(onRetry: _retry),
                ],
              ),
            ),

            // Splash
            if (_showSplash) const Positioned.fill(child: _SplashView()),
          ],
        ),
      ),
    );
  }
}

class _SplashView extends StatelessWidget {
  const _SplashView();

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      color: kOrange,
      child: Stack(
        children: [
          Center(
            child: Image.asset(
              'assets/logo_white.png',
              width: width * 0.62,
              filterQuality: FilterQuality.high,
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 64,
            child: Center(
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflineView extends StatelessWidget {
  const _OfflineView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset('assets/logo_orange.png', width: 170),
            const SizedBox(height: 36),
            const Icon(Icons.wifi_off_rounded, size: 56, color: kOrange),
            const SizedBox(height: 16),
            const Text(
              'ইন্টারনেট সংযোগ নেই',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'আপনার নেট চালু আছে কিনা দেখে আবার চেষ্টা করুন।\nনেট এলে অ্যাপ নিজেই আবার লোড হবে।',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.black54),
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: kOrange,
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('আবার চেষ্টা করুন'),
            ),
          ],
        ),
      ),
    );
  }
}
