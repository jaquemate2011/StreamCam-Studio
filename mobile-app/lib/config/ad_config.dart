import 'package:flutter/foundation.dart';

/// Configuración centralizada de Google AdMob para StreamCam Studio.
///
/// INSTRUCCIONES PARA PRODUCCIÓN (cuando crees tu cuenta en admob.google.com):
/// 1. Reemplaza los IDs reales en `prodAndroidBannerAdUnitId` y `prodIosBannerAdUnitId`.
/// 2. Cambia `useTestAds` a `false`.
/// 3. También reemplaza el App ID de AdMob en:
///    - Android: `mobile-app/android/app/src/main/AndroidManifest.xml`
///      (`com.google.android.gms.ads.APPLICATION_ID`)
///    - iOS: `mobile-app/ios/Runner/Info.plist` (`GADApplicationIdentifier`)
class AdConfig {
  AdConfig._();

  /// Mantener en `true` durante pruebas y compilación inicial para usar
  /// los IDs de prueba oficiales de Google AdMob (evita bloqueos de cuenta).
  /// Cambia a `false` cuando pegues tus IDs reales de AdMob.
  static const bool useTestAds = true;

  // =========================================================================
  // IDs DE PRUEBA OFICIALES DE GOOGLE ADMOB (no modificar)
  // =========================================================================
  static const String testAndroidAppId =
      'ca-app-pub-3940256099942544~3347511713';
  static const String testAndroidBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';

  static const String testIosAppId =
      'ca-app-pub-3940256099942544~1458002511';
  static const String testIosBannerAdUnitId =
      'ca-app-pub-3940256099942544/2934735716';

  // =========================================================================
  // TUS IDs REALES DE GOOGLE ADMOB (pega aquí tus bloques de anuncios reales)
  // =========================================================================
  static const String prodAndroidBannerAdUnitId =
      'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
  static const String prodIosBannerAdUnitId =
      'ca-app-pub-XXXXXXXXXXXXXXXX/ZZZZZZZZZZ';

  /// Devuelve el Banner Ad Unit ID correspondiente a la plataforma actual.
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
