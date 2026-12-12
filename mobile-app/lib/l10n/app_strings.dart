import 'dart:ui';

enum AppLang { es, en, pt, fr }

class AppStrings {
  final AppLang lang;
  const AppStrings(this.lang);

  static AppLang detectSystemLanguage() {
    final code = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    switch (code) {
      case 'en':
        return AppLang.en;
      case 'pt':
        return AppLang.pt;
      case 'fr':
        return AppLang.fr;
      default:
        return AppLang.es;
    }
  }

  String get code => lang.name.toUpperCase();

  String get waitingPc => switch (lang) {
        AppLang.es => 'Esperando PC',
        AppLang.en => 'Waiting for PC',
        AppLang.pt => 'Aguardando PC',
        AppLang.fr => 'En attente du PC',
      };

  String get connectedUsb => switch (lang) {
        AppLang.es => 'CONECTADO POR USB',
        AppLang.en => 'CONNECTED VIA USB',
        AppLang.pt => 'CONECTADO POR USB',
        AppLang.fr => 'CONNECTÉ PAR USB',
      };

  String get connectedWifi => switch (lang) {
        AppLang.es => 'CONECTADO POR WI-FI',
        AppLang.en => 'CONNECTED VIA WI-FI',
        AppLang.pt => 'CONECTADO POR WI-FI',
        AppLang.fr => 'CONNECTÉ EN WI-FI',
      };

  String get connectedBoth => switch (lang) {
        AppLang.es => 'USB + WI-FI ACTIVO',
        AppLang.en => 'USB + WI-FI ACTIVE',
        AppLang.pt => 'USB + WI-FI ATIVO',
        AppLang.fr => 'USB + WI-FI ACTIF',
      };

  String get toastUsb => switch (lang) {
        AppLang.es => 'Conectado por Cable USB (baja latencia)',
        AppLang.en => 'Connected via USB Cable (low latency)',
        AppLang.pt => 'Conectado por Cabo USB (baixa latência)',
        AppLang.fr => 'Connecté par câble USB (basse latence)',
      };

  String toastWifi(String ip) => switch (lang) {
        AppLang.es => ip.isNotEmpty ? 'Conectado por Wi-Fi (PC $ip)' : 'Conectado por Wi-Fi',
        AppLang.en => ip.isNotEmpty ? 'Connected via Wi-Fi (PC $ip)' : 'Connected via Wi-Fi',
        AppLang.pt => ip.isNotEmpty ? 'Conectado por Wi-Fi (PC $ip)' : 'Conectado por Wi-Fi',
        AppLang.fr => ip.isNotEmpty ? 'Connecté en Wi-Fi (PC $ip)' : 'Connecté en Wi-Fi',
      };

  String get toastDisconnected => switch (lang) {
        AppLang.es => 'Desconectado de la PC',
        AppLang.en => 'Disconnected from PC',
        AppLang.pt => 'Desconectado do PC',
        AppLang.fr => 'Déconnecté du PC',
      };

  String get proActive => switch (lang) {
        AppLang.es => 'Pro USD 20/año',
        AppLang.en => 'Pro \$20/yr',
        AppLang.pt => 'Pro US\$ 20/ano',
        AppLang.fr => 'Pro 20 \$/an',
      };

  String get active => switch (lang) {
        AppLang.es => 'Activo',
        AppLang.en => 'Active',
        AppLang.pt => 'Ativo',
        AppLang.fr => 'Actif',
      };

  String get ready => switch (lang) {
        AppLang.es => 'Listo',
        AppLang.en => 'Ready',
        AppLang.pt => 'Pronto',
        AppLang.fr => 'Prêt',
      };

  String get reqShort => switch (lang) {
        AppLang.es => 'Req.',
        AppLang.en => 'Req.',
        AppLang.pt => 'Req.',
        AppLang.fr => 'Req.',
      };

  String get mic => switch (lang) {
        AppLang.es => 'Mic',
        AppLang.en => 'Mic',
        AppLang.pt => 'Mic',
        AppLang.fr => 'Micro',
      };

  String get muted => switch (lang) {
        AppLang.es => 'Silenc.',
        AppLang.en => 'Muted',
        AppLang.pt => 'Mudo',
        AppLang.fr => 'Muet',
      };

  String get rotate90 => switch (lang) {
        AppLang.es => 'Rotar 90°',
        AppLang.en => 'Rotate 90°',
        AppLang.pt => 'Girar 90°',
        AppLang.fr => 'Pivoter 90°',
      };

  String get rearLens => switch (lang) {
        AppLang.es => 'Trasera',
        AppLang.en => 'Back',
        AppLang.pt => 'Traseira',
        AppLang.fr => 'Arrière',
      };

  String get frontLens => switch (lang) {
        AppLang.es => 'Frontal',
        AppLang.en => 'Front',
        AppLang.pt => 'Frontal',
        AppLang.fr => 'Avant',
      };

  String get torch => switch (lang) {
        AppLang.es => 'Luz',
        AppLang.en => 'Light',
        AppLang.pt => 'Luz',
        AppLang.fr => 'Flash',
      };

  String get startingCamera => switch (lang) {
        AppLang.es => 'Iniciando cámara, micrófono y sensor...',
        AppLang.en => 'Starting camera, microphone & sensor...',
        AppLang.pt => 'Iniciando câmera, microfone e sensor...',
        AppLang.fr => 'Démarrage caméra, micro et capteur...',
      };

  String get retry => switch (lang) {
        AppLang.es => 'Reintentar',
        AppLang.en => 'Retry',
        AppLang.pt => 'Tentar novamente',
        AppLang.fr => 'Réessayer',
      };

  String get streamUninterrupted => switch (lang) {
        AppLang.es => 'Tu video continúa activo sin interrupciones.',
        AppLang.en => 'Your video continues smoothly without interruption.',
        AppLang.pt => 'Seu vídeo continua ativo sem interrupções.',
        AppLang.fr => 'Votre vidéo continue sans interruption.',
      };

  String get connectionSheetTitle => switch (lang) {
        AppLang.es => 'Conexión con Windows (Android / iPhone)',
        AppLang.en => 'Windows Connection (Android / iPhone)',
        AppLang.pt => 'Conexão com Windows (Android / iPhone)',
        AppLang.fr => 'Connexion Windows (Android / iPhone)',
      };

  String formatSubtitle(String id) {
    switch (id) {
      case 'auto':
        return switch (lang) {
          AppLang.es => 'Teléfono',
          AppLang.en => 'Phone',
          AppLang.pt => 'Celular',
          AppLang.fr => 'Téléphone',
        };
      case '1:1':
        return switch (lang) {
          AppLang.es => 'Cuadrado',
          AppLang.en => 'Square',
          AppLang.pt => 'Quadrado',
          AppLang.fr => 'Carré',
        };
      case '9:16':
        return 'TikTok / Reels';
      case '16:9':
        return 'YouTube / PC';
      case '4:5':
        return 'Instagram';
      default:
        return id;
    }
  }
}
