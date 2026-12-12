import 'package:flutter/foundation.dart';

/// Configuración centralizada de Google AdMob para StreamCam Studio.
///
/// En builds `--release` (Google Play) usa automáticamente los IDs reales
/// de producción de Google AdMob. En modo debug (`kDebugMode`) mantiene los
/// IDs de prueba oficiales de Google para evitar clics inválidos en desarrollo.
class AdConfig {
  AdConfig._();

  /// `false` = producción activa en builds release.
  static const bool useTestAds = false;

  // =========================================================================
  // IDs REALES DE PRODUCCIÓN DE GOOGLE ADMOB (Android)
  // =========================================================================
  static const String prodAndroidAppId =
      'ca-app-pub-6445154789559640~1634817036';
  static const String prodAndroidBannerAdUnitId =
      'ca-app-pub-6445154789559640/7665038767';

  // IDs de producción iOS (cuando crees la app en AdMob para iOS, pégalos aquí)
  static const String prodIosBannerAdUnitId =
      'ca-app-pub-3940256099942544/2934735716';

  // =========================================================================
  // IDs DE PRUEBA OFICIALES DE GOOGLE ADMOB (solo modo debug)
  // =========================================================================
  static const String testAndroidAppId =
      'ca-app-pub-3940256099942544~3347511713';
  static const String testAndroidBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';

  static const String testIosAppId =
      'ca-app-pub-3940256099942544~1458002511';
  static const String testIosBannerAdUnitId =
      'ca-app-pub-3940256099942544/2934735716';

  /// Devuelve el Banner Ad Unit ID correspondiente a la plataforma y modo actual.
  static String get bannerAdUnitId {
    if (kIsWeb) return '';
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    if (useTestAds || kDebugMode) {
      return isIos ? testIosBannerAdUnitId : testAndroidBannerAdUnitId;
    }
    return isIos ? prodIosBannerAdUnitId : prodAndroidBannerAdUnitId;
  }

  /// Indica si AdMob está soportado en la plataforma actual (Android / iOS).
  static bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }
}
