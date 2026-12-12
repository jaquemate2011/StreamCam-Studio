# Guía rápida de publicación en Google Play Store — StreamCam Studio

Este documento resume los pasos exactos para publicar y comercializar **StreamCam Studio** en Google Play Store con Plan Gratuito (con Google AdMob y marca de agua) y suscripción anual Pro (**USD 25/año**, 100 % sin publicidad y sin marca de agua).

## 1. Crear llave de firma oficial (una sola vez)

Ejecuta en PowerShell (usando el `keytool` de Android Studio):

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v -keystore "e:\Mariano Antigravity\StreamCam Studio\mobile-app\android\upload-keystore.jks" -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias streamcam-upload
```

> **Importante:** Guarda una copia de seguridad de `upload-keystore.jks` y sus contraseñas en un lugar seguro (nunca lo subas a Git).

## 2. Configurar `mobile-app/android/key.properties`

Crea el archivo `mobile-app/android/key.properties` con tus claves:

```properties
storePassword=TU_CLAVE_STORE
keyPassword=TU_CLAVE_KEY
keyAlias=streamcam-upload
storeFile=../upload-keystore.jks
```

[`build.gradle.kts`](../mobile-app/android/app/build.gradle.kts) ya detecta automáticamente `key.properties` al compilar el release oficial.

## 3. Generar el paquete `.aab` firmado para Google Play

```powershell
cd "e:\Mariano Antigravity\StreamCam Studio\mobile-app"
flutter build appbundle --release
```

El archivo listo para subir se genera en:
`mobile-app/build/app/outputs/bundle/release/app-release.aab`

## 4. Subir y comercializar en Google Play Console

1. Crea una cuenta de desarrollador en [play.google.com/console](https://play.google.com/console) (pago único de USD 25).
2. Crea la app **StreamCam Studio** (`applicationId: com.streamcam.studio`).
3. **Monetización (Suscripción USD 25/año + Google AdMob en Plan Gratuito)**:
   - Ve a *Monetizar -> Productos -> Suscripciones* y crea el producto `streamcam_pro_yearly` con plan base anual de **USD 25.00** (100 % sin publicidad y sin marca de agua).
   - Para los anuncios del Plan Gratuito, pega tus IDs reales de AdMob en `mobile-app/lib/config/ad_config.dart` (`useTestAds = false`) y en `AndroidManifest.xml` (`com.google.android.gms.ads.APPLICATION_ID`).
4. **Seguridad de datos y Política de privacidad**:
   - Declara que la cámara y el micrófono se procesan **100% en red local (USB / Wi-Fi privado)** y **no se suben a servidores externos**, y marca "Sí, contiene anuncios" por el uso de **Google AdMob** en el Plan Gratuito.
   - Usa tu URL pública de Política de Privacidad: `https://jaquemate2011.github.io/StreamCam-Studio/privacy.html`.
5. **Ficha de la tienda**:
   - Ícono 512×512: ya generado en `desktop-windows/src-tauri/icons/icon.png`.
   - Capturas de pantalla del teléfono + capturas de Windows (las que ya tomaste muestran el modo USB, 16:9, 4:5 y 1:1).
   - Adjunta la [Guía del Consumidor en PDF](../Guia_Usuario_StreamCam_Studio.pdf) en tu web de soporte/descarga.
