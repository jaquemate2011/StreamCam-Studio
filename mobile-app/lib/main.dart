import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'config/ad_config.dart';
import 'l10n/app_strings.dart';
import 'models/stream_models.dart';
import 'services/camerax_bridge.dart';
import 'services/subscription_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AdConfig.isSupportedPlatform) {
    try {
      await MobileAds.instance.initialize();
    } catch (e) {
      debugPrint('[AdMob] Inicialización omitida: $e');
    }
  }
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF080B11),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const StreamCamMobileApp());
}

class StreamCamMobileApp extends StatelessWidget {
  const StreamCamMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StreamCam Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF080B11),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF6366F1),
          surface: Color(0xFF101521),
        ),
        useMaterial3: true,
      ),
      home: const StudioCameraScreen(),
    );
  }
}

class StudioCameraScreen extends StatefulWidget {
  const StudioCameraScreen({super.key});

  @override
  State<StudioCameraScreen> createState() => _StudioCameraScreenState();
}

class _StudioCameraScreenState extends State<StudioCameraScreen> {
  final CameraXBridge _bridge = CameraXBridge();
  late final SubscriptionService _subscriptionService;

  int _textureId = -1;
  String _wifiIp = 'Detectando...';
  int _port = 47470;
  DeviceCapabilities? _capabilities;
  TelemetrySnapshot? _telemetry;

  bool _loading = true;
  String? _error;
  bool _proSimulated = false;
  bool _micMuted = false;
  double _baseZoomOnPinch = 1.0;
  AppLang _lang = AppStrings.detectSystemLanguage();

  // Banner publicitario discreto de AdMob (solo visible en Plan Gratuito)
  BannerAd? _bannerAd;
  bool _bannerLoaded = false;

  ResolutionChangeResult? _friendlyNotice;
  String _lastConnectionMode = 'none';
  String? _connectionToastText;
  String _connectionToastKind = 'none';
  Timer? _toastTimer;
  Timer? _telemetryTimer;

  @override
  void initState() {
    super.initState();
    _subscriptionService = SubscriptionService(
      onProChanged: (isPro, msg) {
        if (!mounted) return;
        setState(() => _proSimulated = isPro);
        _bridge.setProStatus(isPro);
        if (isPro) {
          _disposeBannerAd();
        } else {
          _loadBannerAd();
        }
        if (msg != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg)),
          );
        }
      },
    );
    _subscriptionService.initialize();
    _loadBannerAd();
    _initCamera();
  }

  void _loadBannerAd() {
    if (_proSimulated || !AdConfig.isSupportedPlatform) return;
    final unitId = AdConfig.bannerAdUnitId;
    if (unitId.isEmpty || _bannerAd != null) return;

    final banner = BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted || _proSimulated) {
            ad.dispose();
            return;
          }
          setState(() {
            _bannerAd = ad as BannerAd;
            _bannerLoaded = true;
          });
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('[AdMob] Banner no cargado: ${err.message}');
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _bannerLoaded = false;
            });
          }
        },
      ),
    );
    banner.load();
  }

  void _disposeBannerAd() {
    _bannerAd?.dispose();
    _bannerAd = null;
    if (mounted && _bannerLoaded) {
      setState(() => _bannerLoaded = false);
    } else {
      _bannerLoaded = false;
    }
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    _toastTimer?.cancel();
    _bannerAd?.dispose();
    _subscriptionService.dispose();
    super.dispose();
  }

  void _showConnectionToast(String mode, String clientIp) {
    _toastTimer?.cancel();
    final t = AppStrings(_lang);
    String text;
    if (mode == 'usb') {
      text = t.toastUsb;
    } else if (mode == 'wifi') {
      text = t.toastWifi(clientIp);
    } else if (mode == 'usb+wifi') {
      text = t.connectedBoth;
    } else {
      text = t.toastDisconnected;
    }

    setState(() {
      _connectionToastText = text;
      _connectionToastKind = mode;
    });

    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _connectionToastText = null);
    });
  }

  Future<void> _initCamera() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final payload = await _bridge.initCamera();
      if (!mounted) return;
      setState(() {
        _textureId = payload.textureId;
        _wifiIp = payload.wifiIp;
        _port = payload.port;
        _capabilities = payload.capabilities;
        _loading = false;
      });

      _telemetryTimer?.cancel();
      _telemetryTimer =
          Timer.periodic(const Duration(milliseconds: 900), (_) async {
        try {
          final snap = await _bridge.getTelemetry();
          if (!mounted) return;
          if (snap.connectionMode != _lastConnectionMode) {
            final prev = _lastConnectionMode;
            _lastConnectionMode = snap.connectionMode;
            if (snap.connectionMode != 'none' || prev != 'none') {
              _showConnectionToast(snap.connectionMode, snap.clientIp);
            }
          }
          setState(() {
            _telemetry = snap;
            _wifiIp = snap.wifiIp;
            _micMuted = snap.audioMuted;
            _capabilities = _capabilities?.copyWith(
              activeAspectRatio: snap.activeAspectRatio,
              manualRotation: snap.manualRotation,
              minZoom: snap.minZoom,
              maxZoom: snap.maxZoom,
              zoomRatio: snap.zoomRatio,
            );
          });
        } catch (_) {}
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _onSelectResolution(ResolutionCapability res) async {
    try {
      final result = await _bridge.setResolution(res.id);
      if (!mounted) return;
      if (!result.applied) {
        setState(() {
          _friendlyNotice = result;
        });
      } else {
        setState(() {
          _friendlyNotice = null;
          _capabilities = _capabilities?.copyWith(
            activeResolution: result.activeResolution,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cambiar resolución: $e')),
      );
    }
  }

  Future<void> _onSelectAspectRatio(AspectFormatOption option) async {
    try {
      final state = await _bridge.setAspectRatio(option.id);
      if (!mounted) return;
      setState(() {
        _capabilities = _capabilities?.copyWith(
          activeAspectRatio: state.activeAspectRatio,
          manualRotation: state.manualRotation,
        );
      });
    } catch (_) {}
  }

  Future<void> _onRotate90() async {
    try {
      final state = await _bridge.rotate90();
      if (!mounted) return;
      setState(() {
        _capabilities = _capabilities?.copyWith(
          activeAspectRatio: state.activeAspectRatio,
          manualRotation: state.manualRotation,
        );
      });
    } catch (_) {}
  }

  Future<void> _onSetZoom(double target) async {
    try {
      final info = await _bridge.setZoom(target);
      if (!mounted) return;
      setState(() {
        _capabilities = _capabilities?.copyWith(
          minZoom: info.minZoom,
          maxZoom: info.maxZoom,
          zoomRatio: info.zoomRatio,
        );
      });
    } catch (_) {}
  }

  Future<void> _onToggleMic() async {
    final nextMuted = !_micMuted;
    setState(() => _micMuted = nextMuted);
    try {
      final info = await _bridge.setAudioConfig(muted: nextMuted);
      if (!mounted) return;
      setState(() => _micMuted = info.muted);
    } catch (_) {}
  }

  Future<void> _onSwitchLens() async {
    try {
      final updated = await _bridge.switchLens();
      if (!mounted) return;
      setState(() {
        _capabilities = updated;
        _friendlyNotice = null;
      });
    } catch (_) {}
  }

  Future<void> _onToggleTorch() async {
    try {
      final enabled = await _bridge.toggleTorch();
      if (!mounted) return;
      setState(() {
        _capabilities = _capabilities?.copyWith(torchEnabled: enabled);
      });
    } catch (_) {}
  }

  void _showConnectionSheet() {
    final mode = _telemetry?.connectionMode ?? 'none';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101521),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.sensors_rounded, color: Color(0xFF38BDF8)),
                  SizedBox(width: 10),
                  Text(
                    'Estado de conexión con Windows',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _infoTile(
                icon: Icons.usb_rounded,
                title: mode == 'usb' || mode == 'usb+wifi'
                    ? 'Cable USB — CONECTADO'
                    : 'Cable USB (Gratis • Baja latencia)',
                subtitle:
                    'Conecta el cable USB con Depuración USB activa. StreamCam Studio en Windows configura adb forward tcp:$_port automáticamente.',
                accent: const Color(0xFF10B981),
                highlighted: mode == 'usb' || mode == 'usb+wifi',
              ),
              const SizedBox(height: 10),
              _infoTile(
                icon: Icons.wifi_rounded,
                title: mode == 'wifi' || mode == 'usb+wifi'
                    ? 'Wi-Fi mDNS — CONECTADO'
                    : 'Wi-Fi automático (mDNS activo)',
                subtitle:
                    'Transmitiendo como _streamcam._tcp en $_wifiIp:$_port. Tu PC detectará este teléfono automáticamente en la misma red.',
                accent: const Color(0xFF38BDF8),
                highlighted: mode == 'wifi' || mode == 'usb+wifi',
              ),
              const SizedBox(height: 12),
              if (_capabilities != null)
                Text(
                  'Sensor: ${_capabilities!.manufacturer} ${_capabilities!.deviceModel} • Zoom: ${_capabilities!.minZoom.toStringAsFixed(1)}x–${_capabilities!.maxZoom.toStringAsFixed(1)}x',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _infoTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    bool highlighted = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlighted
            ? accent.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlighted
              ? accent.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 4),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF94A3B8), height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormatGuideOverlay(String activeAspect) {
    final opt = AspectFormatOption.all.firstWhere(
      (e) => e.id == activeAspect,
      orElse: () => AspectFormatOption.all.first,
    );
    if (opt.ratio == null) return const SizedBox.shrink();

    return IgnorePointer(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 95),
          child: AspectRatio(
            aspectRatio: opt.ratio!,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.72),
                  width: 1.6,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Align(
                alignment: Alignment.topRight,
                child: Container(
                  margin: const EdgeInsets.all(6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF080B11).withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${opt.title} • ${opt.subtitle}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFBAE6FD),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showProSheet() {
    final t = AppStrings(_lang);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101521),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.workspace_premium_rounded,
                      color: Color(0xFFA855F7), size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _proSimulated
                          ? t.proSheetActiveTitle
                          : 'StreamCam Studio Pro (${_subscriptionService.priceLabel})',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.proSheetFreeTitle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6EE7B7),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t.proSheetFreeDesc,
                      style: const TextStyle(
                        fontSize: 11.8,
                        color: Color(0xFF94A3B8),
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF7C3AED).withValues(alpha: 0.18),
                      const Color(0xFF0284C7).withValues(alpha: 0.12),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFA855F7).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  t.proSheetProDesc,
                  style: const TextStyle(
                      fontSize: 12.3, color: Color(0xFFE2E8F0), height: 1.5),
                ),
              ),
              const SizedBox(height: 16),
              if (!_proSimulated)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () async {
                    final err = await _subscriptionService.buyYearlyPro();
                    if (!context.mounted) return;
                    if (err != null) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(err)),
                      );
                    }
                  },
                  icon: const Icon(Icons.star_rounded),
                  label: Text(
                    t.proSubscribeCta(_subscriptionService.priceLabel),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await _subscriptionService.restore();
                  if (!context.mounted) return;
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: Text(t.restorePurchase),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Barra inferior discreta de Google AdMob (nunca cubre el área de la cámara).
  /// Se oculta inmediatamente al activar Plan Pro (USD 25/año).
  Widget _buildBottomAdBar(AppStrings t) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF080B11),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _bannerLoaded && _bannerAd != null
              ? _bannerAd!.size.height.toDouble()
              : 50,
          child: Center(
            child: _bannerLoaded && _bannerAd != null
                ? SizedBox(
                    width: _bannerAd!.size.width.toDouble(),
                    height: _bannerAd!.size.height.toDouble(),
                    child: AdWidget(ad: _bannerAd!),
                  )
                : InkWell(
                    onTap: _showProSheet,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.workspace_premium_rounded,
                              size: 14, color: Color(0xFFC084FC)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              t.adStripFallback,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  void _cycleLanguage() {
    const order = AppLang.values;
    final nextIdx = (order.indexOf(_lang) + 1) % order.length;
    setState(() => _lang = order[nextIdx]);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStrings(_lang);
    final caps = _capabilities;
    final resolutions =
        caps?.resolutions ?? DeviceCapabilities.defaultResolutions;
    final activeRes = caps?.activeResolution ?? '1080p';
    final activeAspect = caps?.activeAspectRatio ?? 'auto';
    final manualRot = caps?.manualRotation ?? 0;
    final minZoom = caps?.minZoom ?? 1.0;
    final maxZoom = caps?.maxZoom ?? 8.0;
    final currentZoom = (caps?.zoomRatio ?? 1.0).clamp(minZoom, maxZoom);
    final connMode = _telemetry?.connectionMode ?? 'none';
    final audioLevel = _micMuted ? 0.0 : (_telemetry?.audioLevel ?? 0.0);

    final isUsb = connMode == 'usb' || connMode == 'usb+wifi';
    final isWifi = connMode == 'wifi';

    final zoomPresets = <double>[
      if (minZoom < 0.95) double.parse(minZoom.toStringAsFixed(1)),
      1.0,
      if (maxZoom >= 2.0) 2.0,
      if (maxZoom >= 3.0) 3.0,
      if (maxZoom >= 5.0) 5.0,
    ];

    return Scaffold(
      bottomNavigationBar: _proSimulated ? null : _buildBottomAdBar(t),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Vista previa CameraX con gesto pellizcar para Zoom (Pinch-to-zoom)
          if (_textureId >= 0)
            GestureDetector(
              onScaleStart: (_) {
                _baseZoomOnPinch = currentZoom;
              },
              onScaleUpdate: (details) {
                if ((details.scale - 1.0).abs() > 0.02) {
                  final next = (_baseZoomOnPinch * details.scale)
                      .clamp(minZoom, maxZoom);
                  _onSetZoom(next);
                }
              },
              child: Container(
                color: Colors.black,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: Texture(textureId: _textureId),
                  ),
                ),
              ),
            )
          else if (_loading)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Color(0xFF38BDF8)),
                  const SizedBox(height: 14),
                  Text(t.startingCamera),
                ],
              ),
            )
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.videocam_off_rounded,
                        size: 52, color: Color(0xFF38BDF8)),
                    const SizedBox(height: 14),
                    Text(
                      _error ?? 'Permiso de cámara requerido',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFCBD5E1)),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _initCamera,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(t.retry),
                    ),
                  ],
                ),
              ),
            ),

          if (_textureId >= 0) _buildFormatGuideOverlay(activeAspect),

          // 2. Gradiente sutil
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF080B11).withValues(alpha: 0.8),
                    Colors.transparent,
                    Colors.transparent,
                    const Color(0xFF080B11).withValues(alpha: 0.94),
                  ],
                  stops: const [0.0, 0.24, 0.54, 1.0],
                ),
              ),
            ),
          ),

          // 3. Barra superior: Aviso claro USB / Wi-Fi + Pro + Telemetría + Nivel de Micrófono
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: _showConnectionSheet,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: isUsb
                                ? const Color(0xFF10B981).withValues(alpha: 0.22)
                                : isWifi
                                    ? const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.22)
                                    : const Color(0xFF101521)
                                        .withValues(alpha: 0.82),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isUsb
                                  ? const Color(0xFF10B981)
                                  : isWifi
                                      ? const Color(0xFF38BDF8)
                                      : Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isUsb
                                    ? Icons.usb_rounded
                                    : isWifi
                                        ? Icons.wifi_rounded
                                        : Icons.sensors_rounded,
                                size: 15,
                                color: isUsb
                                    ? const Color(0xFF6EE7B7)
                                    : isWifi
                                        ? const Color(0xFF7DD3FC)
                                        : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                connMode == 'usb+wifi'
                                    ? t.connectedBoth
                                    : isUsb
                                        ? t.connectedUsb
                                        : isWifi
                                            ? t.connectedWifi
                                            : '${t.waitingPc} • :$_port',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      // Selector rápido de idioma (ES / EN / PT / FR)
                      GestureDetector(
                        onTap: _cycleLanguage,
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF101521).withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.language_rounded,
                                  size: 13, color: Color(0xFF38BDF8)),
                              const SizedBox(width: 4),
                              Text(
                                t.code,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: _showProSheet,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: _proSimulated
                                ? const Color(0xFFA855F7).withValues(alpha: 0.28)
                                : const Color(0xFF101521).withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _proSimulated
                                  ? const Color(0xFFA855F7)
                                  : Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.workspace_premium_rounded,
                                size: 14,
                                color: _proSimulated
                                    ? const Color(0xFFE9D5FF)
                                    : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _proSimulated ? t.proActive : 'Pro',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Banner emergente cuando cambia la conexión (USB / Wi-Fi / Desconectado)
                  if (_connectionToastText != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: (_connectionToastKind == 'usb' ||
                                _connectionToastKind == 'usb+wifi')
                            ? const Color(0xFF065F46).withValues(alpha: 0.94)
                            : _connectionToastKind == 'wifi'
                                ? const Color(0xFF0C4A6E).withValues(alpha: 0.94)
                                : const Color(0xFF1E293B).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _connectionToastKind == 'usb' ||
                                    _connectionToastKind == 'usb+wifi'
                                ? Icons.usb_rounded
                                : _connectionToastKind == 'wifi'
                                    ? Icons.wifi_rounded
                                    : Icons.link_off_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _connectionToastText!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Telemetría + mini medidor de micrófono
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _miniChip(
                        '${(_telemetry?.fps ?? 30).round()} FPS',
                        Icons.speed_rounded,
                      ),
                      _miniChip(
                        '${currentZoom.toStringAsFixed(1)}x',
                        Icons.zoom_in_rounded,
                      ),
                      if (_telemetry != null)
                        _miniChip(
                          '${_telemetry!.outputWidth}×${_telemetry!.outputHeight}',
                          Icons.aspect_ratio_rounded,
                        ),
                      _miniChip(_wifiIp, Icons.wifi_rounded),
                      // Mini VU Meter de micrófono en vivo
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B0E14).withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              size: 12,
                              color: _micMuted
                                  ? const Color(0xFFF43F5E)
                                  : const Color(0xFF10B981),
                            ),
                            const SizedBox(width: 5),
                            SizedBox(
                              width: 42,
                              height: 6,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  value: audioLevel.clamp(0.0, 1.0),
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.14),
                                  color: audioLevel > 0.8
                                      ? const Color(0xFFF43F5E)
                                      : const Color(0xFF10B981),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 4. Panel inferior: Aviso + Zoom + Marca de agua + Formatos + Resoluciones + Acciones
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_friendlyNotice != null) ...[
                      _buildFriendlyNoticeCard(_friendlyNotice!),
                      const SizedBox(height: 8),
                    ],

                    // Fila rápida de Zoom (presets + lectura actual) + Marca de agua a la derecha
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 4),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0B0E14).withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: zoomPresets.map((z) {
                              final selected = (currentZoom - z).abs() < 0.18;
                              return GestureDetector(
                                onTap: () => _onSetZoom(z),
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.3)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    z == z.roundToDouble()
                                        ? '${z.toInt()}x'
                                        : '${z.toStringAsFixed(1)}x',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? const Color(0xFFBAE6FD)
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const Spacer(),
                        // Marca de agua pequeña y semitransparente (esquina inferior derecha)
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: _proSimulated ? 0.0 : 1.0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B0E14)
                                  .withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'StreamCam Studio',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                    color: Colors.white.withValues(alpha: 0.56),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF101521).withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Fila 1: Selector de Formato / Relación de Aspecto
                          SizedBox(
                            height: 46,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: AspectFormatOption.all.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (context, index) {
                                final opt = AspectFormatOption.all[index];
                                final isSelected = activeAspect == opt.id;
                                return GestureDetector(
                                  onTap: () => _onSelectAspectRatio(opt),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 11, vertical: 5),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      color: isSelected
                                          ? const Color(0xFF38BDF8)
                                              .withValues(alpha: 0.22)
                                          : Colors.white
                                              .withValues(alpha: 0.04),
                                      border: Border.all(
                                        color: isSelected
                                            ? const Color(0xFF38BDF8)
                                            : Colors.white
                                                .withValues(alpha: 0.09),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          opt.title,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: isSelected
                                                ? const Color(0xFFBAE6FD)
                                                : Colors.white,
                                          ),
                                        ),
                                        Text(
                                          t.formatSubtitle(opt.id),
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Fila 2: Resoluciones SIEMPRE VISIBLES (720p HD, 1080p FHD, 4K, 8K)
                          Row(
                            children: resolutions.map((res) {
                              final isActive = res.id == activeRes;
                              final isUnsupported = !res.supported;
                              return Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 3),
                                  child: GestureDetector(
                                    onTap: () => _onSelectResolution(res),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8, horizontal: 4),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(11),
                                        gradient: isActive
                                            ? const LinearGradient(
                                                colors: [
                                                  Color(0xFF0284C7),
                                                  Color(0xFF4F46E5),
                                                ],
                                              )
                                            : null,
                                        color: isActive
                                            ? null
                                            : Colors.white
                                                .withValues(alpha: 0.04),
                                        border: Border.all(
                                          color: isActive
                                              ? const Color(0xFF38BDF8)
                                              : isUnsupported
                                                  ? const Color(0xFFF59E0B)
                                                      .withValues(alpha: 0.35)
                                                  : Colors.white
                                                      .withValues(alpha: 0.09),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            res.id == '720p'
                                                ? '720p HD'
                                                : res.id == '1080p'
                                                    ? '1080p FHD'
                                                    : res.label,
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            isActive
                                                ? t.active
                                                : res.supported
                                                    ? t.ready
                                                    : t.reqShort,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: isActive
                                                  ? Colors.white
                                                  : res.supported
                                                      ? const Color(0xFF6EE7B7)
                                                      : const Color(0xFFFCD34D),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),

                          // Fila 3: Controles rápidos (Mic, Rotar 90°, Lente, Luz)
                          Row(
                            children: [
                              Expanded(
                                child: _actionButton(
                                  icon: _micMuted
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded,
                                  label: _micMuted ? t.muted : t.mic,
                                  active: !_micMuted,
                                  onTap: _onToggleMic,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _actionButton(
                                  icon: Icons.rotate_right_rounded,
                                  label: manualRot == 0
                                      ? t.rotate90
                                      : '$manualRot°',
                                  active: manualRot != 0,
                                  onTap: _onRotate90,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _actionButton(
                                  icon: Icons.cameraswitch_rounded,
                                  label: caps?.activeLens == 'front'
                                      ? t.frontLens
                                      : t.rearLens,
                                  onTap: _onSwitchLens,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _actionButton(
                                  icon: caps?.torchEnabled == true
                                      ? Icons.flashlight_on_rounded
                                      : Icons.flashlight_off_rounded,
                                  label: t.torch,
                                  active: caps?.torchEnabled == true,
                                  onTap: caps?.torchAvailable == true
                                      ? _onToggleTorch
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniChip(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0E14).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: const Color(0xFF38BDF8)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    bool active = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF38BDF8).withValues(alpha: 0.2)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active
                  ? const Color(0xFF38BDF8)
                  : Colors.white.withValues(alpha: 0.09),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFriendlyNoticeCard(ResolutionChangeResult notice) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF121826).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 20,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline_rounded,
                  color: Color(0xFFFCD34D), size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  notice.noticeTitle ?? 'Resolución no disponible',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: Color(0xFFFCD34D),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => setState(() => _friendlyNotice = null),
                child: const Icon(Icons.close_rounded,
                    size: 18, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            notice.noticeMessage ??
                'Tu dispositivo no admite esta resolución en vivo.',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFFCBD5E1),
              height: 1.4,
            ),
          ),
          if (notice.requirements.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...notice.requirements.map(
              (req) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        size: 14, color: Color(0xFF38BDF8)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        req,
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFFE2E8F0)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          const Text(
            'Tu video continúa activo sin interrupciones.',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6EE7B7),
            ),
          ),
        ],
      ),
    );
  }
}
