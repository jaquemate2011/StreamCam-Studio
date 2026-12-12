# Guía rápida de publicación en Google Play Store — StreamCam Studio

Este documento resume los pasos exactos para publicar y comercializar **StreamCam Studio** en Google Play Store con suscripción anual (**USD 20/año**).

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
3. **Monetización (Suscripción USD 20/año)**:
   - Ve a *Monetizar -> Productos -> Suscripciones* y crea el producto `streamcam_pro_yearly` con plan base anual de **USD 20.00**.
   - En la siguiente iteración comercial reemplazamos el interruptor de prueba ("Simular Pro") por el paquete oficial `in_app_purchase` de Flutter conectado a `streamcam_pro_yearly` (Android Play Billing + Apple StoreKit).
4. **Seguridad de datos y Política de privacidad**:
   - Declara que la cámara y el micrófono se procesan **100% en red local (USB / Wi-Fi privado)** y **no se suben a servidores externos ni se recopilan datos personales**.
   - Publica una URL pública sencilla de Política de Privacidad y otra de descarga del instalador de Windows (`StreamCam Studio Setup.exe`) / Mac.
5. **Ficha de la tienda**:
   - Ícono 512×512: ya generado en `desktop-windows/src-tauri/icons/icon.png`.
   - Capturas de pantalla del teléfono + capturas de Windows (las que ya tomaste muestran el modo USB, 16:9, 4:5 y 1:1).
   - Adjunta la [Guía del Consumidor en PDF](../Guia_Usuario_StreamCam_Studio.pdf) en tu web de soporte/descarga.
