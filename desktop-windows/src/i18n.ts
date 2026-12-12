// Para sumar Italiano ("it") u otros idiomas: agrégala a LangCode, LANGUAGE_OPTIONS y DICT.
export type LangCode = "es" | "en" | "pt" | "fr";

export const LANGUAGE_OPTIONS: { code: LangCode; label: string }[] = [
  { code: "es", label: "ES" },
  { code: "en", label: "EN" },
  { code: "pt", label: "PT" },
  { code: "fr", label: "FR" },
];

export function detectInitialLang(): LangCode {
  try {
    const saved = localStorage.getItem("streamcam_lang") as LangCode | null;
    if (saved && ["es", "en", "pt", "fr"].includes(saved)) return saved;
  } catch {
    // Sin localStorage
  }
  const nav = (navigator.language || "es").slice(0, 2).toLowerCase();
  if (nav === "en" || nav === "pt" || nav === "fr") return nav;
  return "es";
}

export interface DesktopStrings {
  brandSub: string;
  noConnection: string;
  connectedUsb: string;
  connectedWifi: string;
  demoPreview: string;
  proActivePill: string;
  freeModePill: string;
  emptyTitle: string;
  emptyDesc: string;
  detectUsb: string;
  tryDemo: string;
  formatLabel: string;
  zoomLabel: string;
  qualityLabel: string;
  rotate90: string;
  lens: string;
  light: string;
  mirror: string;
  active: string;
  ready: string;
  reqShort: string;
  uninterruptedFooter: string;
  phoneConnectionTitle: string;
  usbFreeBadge: string;
  usbTab: string;
  wifiTab: string;
  noUsbDevices: string;
  refreshUsb: string;
  searching: string;
  connect: string;
  disconnect: string;
  disconnectWifi: string;
  listeningWifi: string;
  manualIpPlaceholder: string;
  join: string;
  micTitle: string;
  micPhone: string;
  micExternal: string;
  micOff: string;
  micOffTag: string;
  micMutedTag: string;
  gain: string;
  listenRoute: string;
  listenRoutePhoneSub: string;
  listenRouteExtSub: string;
  syncAv: string;
  realtimeAudioBuffer: string;
  outputPrefix: string;
  vcamTitle: string;
  vcamLive: string;
  vcamIdle: string;
  vcamStart: string;
  vcamStop: string;
  croppedOutput: string;
  framesSent: string;
  watermarkTitle: string;
  simProTitle: string;
  simProOnSub: string;
  simProOffSub: string;
  adSpaceTag: string;
  adSpaceTitle: string;
  adSpaceDesc: string;
  adSpaceCta: string;
  toastUsbTitle: string;
  toastUsbSub: string;
  toastWifiTitle: string;
  toastWifiSub: string;
  toastOffTitle: string;
  toastOffSub: string;
  formatSubs: Record<string, string>;
}

const DICT: Record<LangCode, DesktopStrings> = {
  es: {
    brandSub: "Estudio webcam para Android & iPhone • USB gratis y Wi-Fi mDNS",
    noConnection: "Sin conexión (USB / Wi-Fi)",
    connectedUsb: "Conectado por USB",
    connectedWifi: "Conectado por Wi-Fi",
    demoPreview: "Vista previa interactiva",
    proActivePill: "Pro activo (USD 25/año)",
    freeModePill: "Gratis • Pro USD 25/año",
    emptyTitle: "Conecta tu Android o iPhone",
    emptyDesc:
      "Conecta tu teléfono Android por cable USB gratuito (ADB automático) o usa Wi-Fi mDNS / Bonjour para Android e iPhone en la misma red.",
    detectUsb: "Detectar por USB",
    tryDemo: "Probar interfaz (Demo)",
    formatLabel: "Formato",
    zoomLabel: "Zoom",
    qualityLabel: "Calidad",
    rotate90: "Rotar 90°",
    lens: "Lente",
    light: "Luz",
    mirror: "Espejo",
    active: "Activo",
    ready: "Listo",
    reqShort: "Req.",
    uninterruptedFooter: "Tu transmisión continúa fluida sin interrupciones.",
    phoneConnectionTitle: "Conexión (Android / iPhone)",
    usbFreeBadge: "USB Gratis",
    usbTab: "Cable USB",
    wifiTab: "Wi-Fi mDNS",
    noUsbDevices:
      "No se detectaron teléfonos Android por USB. Activa Depuración USB o usa la pestaña Wi-Fi (compatible con Android e iPhone).",
    refreshUsb: "Actualizar USB",
    searching: "Buscando...",
    connect: "Conectar",
    disconnect: "Desconectar",
    disconnectWifi: "Desconectar Wi-Fi",
    listeningWifi:
      "Buscando dispositivos Android e iPhone (_streamcam._tcp) en tu red Wi-Fi...",
    manualIpPlaceholder: "IP manual (ej. 192.168.1.45)",
    join: "Unir",
    micTitle: "Micrófono (Audio)",
    micPhone: "Celular",
    micExternal: "Externo",
    micOff: "Off",
    micOffTag: "Apagado",
    micMutedTag: "Silenciado",
    gain: "Ganancia",
    listenRoute: "Escuchar / Enrutar audio",
    listenRoutePhoneSub: "Envía el mic del celular a tu salida o cable virtual",
    listenRouteExtSub: "Monitoreo local del micrófono externo",
    syncAv: "Sync A/V",
    realtimeAudioBuffer: "Audio en tiempo real • Buffer:",
    outputPrefix: "Salida:",
    vcamTitle: "Cámara Virtual (Windows)",
    vcamLive: "Emitiendo",
    vcamIdle: "En espera",
    vcamStart: "Activar Cámara Virtual",
    vcamStop: "Detener Cámara Virtual",
    croppedOutput: "Salida recortada",
    framesSent: "Frames enviados",
    watermarkTitle: "Plan Gratis y Plan Pro",
    simProTitle: "Plan Pro (USD 25/año)",
    simProOnSub: "100% sin publicidad y sin marca de agua",
    simProOffSub: "Plan Gratis: todas las funciones + publicidad y marca de agua",
    adSpaceTag: "Espacio publicitario • Plan Gratis",
    adSpaceTitle: "Experiencia 100% sin publicidad ni marca de agua",
    adSpaceDesc:
      "USB gratis, Wi-Fi, 4K/8K y formatos creadores ya están desbloqueados. Pasa a Pro por USD 25/año (streamcam_pro_yearly) para quitar anuncios y marca de agua.",
    adSpaceCta: "Pasar a Pro — USD 25/año",
    toastUsbTitle: "Conectado por Cable USB",
    toastUsbSub: "Conexión gratuita de baja latencia vía ADB",
    toastWifiTitle: "Conectado por Wi-Fi",
    toastWifiSub: "Red local",
    toastOffTitle: "Teléfono desconectado",
    toastOffSub: "Puedes volver a conectar por Cable USB o Wi-Fi cuando quieras.",
    formatSubs: {
      auto: "Teléfono",
      "9:16": "TikTok / Reels",
      "16:9": "YouTube / PC",
      "4:5": "Instagram",
      "1:1": "Cuadrado",
    },
  },
  en: {
    brandSub: "Webcam studio for Android & iPhone • Free USB & Wi-Fi mDNS",
    noConnection: "Not connected (USB / Wi-Fi)",
    connectedUsb: "Connected via USB",
    connectedWifi: "Connected via Wi-Fi",
    demoPreview: "Interactive preview",
    proActivePill: "Pro Active ($25/yr)",
    freeModePill: "Free • Go Pro ($25/yr)",
    emptyTitle: "Connect your Android or iPhone",
    emptyDesc:
      "Plug in Android via free USB cable (auto ADB) or connect Android & iPhone automatically over Wi-Fi mDNS / Bonjour on your local network.",
    detectUsb: "Detect USB",
    tryDemo: "Try UI (Demo)",
    formatLabel: "Format",
    zoomLabel: "Zoom",
    qualityLabel: "Quality",
    rotate90: "Rotate 90°",
    lens: "Lens",
    light: "Light",
    mirror: "Mirror",
    active: "Active",
    ready: "Ready",
    reqShort: "Req.",
    uninterruptedFooter: "Your stream continues smoothly without interruption.",
    phoneConnectionTitle: "Phone Connection (Android / iPhone)",
    usbFreeBadge: "Free USB",
    usbTab: "USB Cable",
    wifiTab: "Wi-Fi mDNS",
    noUsbDevices:
      "No Android USB phones detected. Enable USB Debugging or use the Wi-Fi tab (supports both Android & iPhone).",
    refreshUsb: "Refresh USB",
    searching: "Scanning...",
    connect: "Connect",
    disconnect: "Disconnect",
    disconnectWifi: "Disconnect Wi-Fi",
    listeningWifi:
      "Discovering Android & iPhone devices (_streamcam._tcp) on your Wi-Fi...",
    manualIpPlaceholder: "Manual IP (e.g. 192.168.1.45)",
    join: "Join",
    micTitle: "Microphone (Audio)",
    micPhone: "Phone",
    micExternal: "External",
    micOff: "Off",
    micOffTag: "Off",
    micMutedTag: "Muted",
    gain: "Gain",
    listenRoute: "Monitor / Route audio",
    listenRoutePhoneSub: "Routes phone mic to your speakers or virtual cable",
    listenRouteExtSub: "Local external microphone monitoring",
    syncAv: "A/V Sync",
    realtimeAudioBuffer: "Real-time audio • Buffer:",
    outputPrefix: "Output:",
    vcamTitle: "Virtual Camera (Windows)",
    vcamLive: "Streaming",
    vcamIdle: "Standby",
    vcamStart: "Start Virtual Camera",
    vcamStop: "Stop Virtual Camera",
    croppedOutput: "Cropped output",
    framesSent: "Frames pushed",
    watermarkTitle: "Free & Pro Plan",
    simProTitle: "Pro Plan ($25/yr)",
    simProOnSub: "100% ad-free & watermark-free",
    simProOffSub: "Free Plan: all features unlocked + discreet ads & watermark",
    adSpaceTag: "Ad Space • Free Plan",
    adSpaceTitle: "100% Ad-Free & Watermark-Free Studio",
    adSpaceDesc:
      "Free USB, Wi-Fi, 4K/8K & creator formats are already unlocked. Upgrade to Pro ($25/yr) to remove all ads and the watermark.",
    adSpaceCta: "Go Pro — $25/yr",
    toastUsbTitle: "Connected via USB Cable",
    toastUsbSub: "Free low-latency ADB connection",
    toastWifiTitle: "Connected via Wi-Fi",
    toastWifiSub: "Local network",
    toastOffTitle: "Phone disconnected",
    toastOffSub: "Reconnect anytime via USB Cable or Wi-Fi.",
    formatSubs: {
      auto: "Phone",
      "9:16": "TikTok / Reels",
      "16:9": "YouTube / PC",
      "4:5": "Instagram",
      "1:1": "Square",
    },
  },
  pt: {
    brandSub: "Estúdio webcam para Android e iPhone • USB grátis e Wi-Fi mDNS",
    noConnection: "Sem conexão (USB / Wi-Fi)",
    connectedUsb: "Conectado por USB",
    connectedWifi: "Conectado por Wi-Fi",
    demoPreview: "Pré-visualização interativa",
    proActivePill: "Pro ativo (US$ 25/ano)",
    freeModePill: "Grátis • Pro US$ 25/ano",
    emptyTitle: "Conecte seu Android ou iPhone",
    emptyDesc:
      "Conecte seu Android por cabo USB gratuito (ADB automático) ou use Wi-Fi mDNS / Bonjour para Android e iPhone na mesma rede.",
    detectUsb: "Detectar USB",
    tryDemo: "Testar interface (Demo)",
    formatLabel: "Formato",
    zoomLabel: "Zoom",
    qualityLabel: "Qualidade",
    rotate90: "Girar 90°",
    lens: "Lente",
    light: "Luz",
    mirror: "Espelho",
    active: "Ativo",
    ready: "Pronto",
    reqShort: "Req.",
    uninterruptedFooter: "Sua transmissão continua fluida sem interrupções.",
    phoneConnectionTitle: "Conexão (Android / iPhone)",
    usbFreeBadge: "USB Grátis",
    usbTab: "Cabo USB",
    wifiTab: "Wi-Fi mDNS",
    noUsbDevices:
      "Nenhum Android detectado por USB. Ative a Depuração USB ou use a aba Wi-Fi (Android e iPhone).",
    refreshUsb: "Atualizar USB",
    searching: "Buscando...",
    connect: "Conectar",
    disconnect: "Desconectar",
    disconnectWifi: "Desconectar Wi-Fi",
    listeningWifi:
      "Procurando dispositivos Android e iPhone (_streamcam._tcp) no Wi-Fi...",
    manualIpPlaceholder: "IP manual (ex. 192.168.1.45)",
    join: "Entrar",
    micTitle: "Microfone (Áudio)",
    micPhone: "Celular",
    micExternal: "Externo",
    micOff: "Off",
    micOffTag: "Desligado",
    micMutedTag: "Mudo",
    gain: "Ganho",
    listenRoute: "Ouvir / Rotear áudio",
    listenRoutePhoneSub: "Envia o microfone do celular para saída ou cabo virtual",
    listenRouteExtSub: "Monitoramento local do microfone externo",
    syncAv: "Sync A/V",
    realtimeAudioBuffer: "Áudio em tempo real • Buffer:",
    outputPrefix: "Saída:",
    vcamTitle: "Câmera Virtual (Windows)",
    vcamLive: "Transmitindo",
    vcamIdle: "Em espera",
    vcamStart: "Ativar Câmera Virtual",
    vcamStop: "Parar Câmera Virtual",
    croppedOutput: "Saída recortada",
    framesSent: "Frames enviados",
    watermarkTitle: "Plano Grátis e Plano Pro",
    simProTitle: "Plano Pro (US$ 25/ano)",
    simProOnSub: "100% sem publicidade e sem marca d'água",
    simProOffSub: "Plano Grátis: todos os recursos + anúncios discretos e marca d'água",
    adSpaceTag: "Espaço publicitário • Plano Grátis",
    adSpaceTitle: "Experiência 100% sem publicidade e sem marca d'água",
    adSpaceDesc:
      "USB grátis, Wi-Fi, 4K/8K e formatos criadores já liberados. Assine o Pro por US$ 25/ano para remover anúncios e marca d'água.",
    adSpaceCta: "Assinar Pro — US$ 25/ano",
    toastUsbTitle: "Conectado por Cabo USB",
    toastUsbSub: "Conexão gratuita de baixa latência via ADB",
    toastWifiTitle: "Conectado por Wi-Fi",
    toastWifiSub: "Rede local",
    toastOffTitle: "Celular desconectado",
    toastOffSub: "Reconecte quando quiser por Cabo USB ou Wi-Fi.",
    formatSubs: {
      auto: "Celular",
      "9:16": "TikTok / Reels",
      "16:9": "YouTube / PC",
      "4:5": "Instagram",
      "1:1": "Quadrado",
    },
  },
  fr: {
    brandSub: "Studio webcam pour Android & iPhone • USB gratuit et Wi-Fi mDNS",
    noConnection: "Non connecté (USB / Wi-Fi)",
    connectedUsb: "Connecté par USB",
    connectedWifi: "Connecté en Wi-Fi",
    demoPreview: "Aperçu interactif",
    proActivePill: "Pro actif (25 $/an)",
    freeModePill: "Gratuit • Pro 25 $/an",
    emptyTitle: "Connectez votre Android ou iPhone",
    emptyDesc:
      "Branchez votre Android par câble USB gratuit (ADB auto) ou utilisez le Wi-Fi mDNS / Bonjour pour Android et iPhone sur le même réseau.",
    detectUsb: "Détecter USB",
    tryDemo: "Essayer l'interface (Démo)",
    formatLabel: "Format",
    zoomLabel: "Zoom",
    qualityLabel: "Qualité",
    rotate90: "Pivoter 90°",
    lens: "Objectif",
    light: "Flash",
    mirror: "Miroir",
    active: "Actif",
    ready: "Prêt",
    reqShort: "Req.",
    uninterruptedFooter: "Votre vidéo continue sans interruption.",
    phoneConnectionTitle: "Connexion (Android / iPhone)",
    usbFreeBadge: "USB Gratuit",
    usbTab: "Câble USB",
    wifiTab: "Wi-Fi mDNS",
    noUsbDevices:
      "Aucun Android détecté en USB. Activez le débogage USB ou utilisez l'onglet Wi-Fi (Android et iPhone).",
    refreshUsb: "Actualiser USB",
    searching: "Recherche...",
    connect: "Connecter",
    disconnect: "Déconnecter",
    disconnectWifi: "Déconnecter Wi-Fi",
    listeningWifi:
      "Recherche d'appareils Android et iPhone (_streamcam._tcp) sur le Wi-Fi...",
    manualIpPlaceholder: "IP manuelle (ex. 192.168.1.45)",
    join: "Joindre",
    micTitle: "Microphone (Audio)",
    micPhone: "Téléphone",
    micExternal: "Externe",
    micOff: "Off",
    micOffTag: "Éteint",
    micMutedTag: "Muet",
    gain: "Gain",
    listenRoute: "Écouter / Router l'audio",
    listenRoutePhoneSub: "Envoie le micro du téléphone vers la sortie ou câble virtuel",
    listenRouteExtSub: "Retour local du micro externe",
    syncAv: "Sync A/V",
    realtimeAudioBuffer: "Audio temps réel • Tampon :",
    outputPrefix: "Sortie :",
    vcamTitle: "Caméra Virtuelle (Windows)",
    vcamLive: "En direct",
    vcamIdle: "En attente",
    vcamStart: "Activer la Caméra Virtuelle",
    vcamStop: "Arrêter la Caméra Virtuelle",
    croppedOutput: "Sortie recadrée",
    framesSent: "Images envoyées",
    watermarkTitle: "Offre Gratuite et Pro",
    simProTitle: "Offre Pro (25 $/an)",
    simProOnSub: "100 % sans publicité et sans filigrane",
    simProOffSub: "Gratuit : toutes les fonctions + pub discrète et filigrane",
    adSpaceTag: "Espace publicitaire • Gratuit",
    adSpaceTitle: "Expérience 100 % sans publicité ni filigrane",
    adSpaceDesc:
      "USB gratuit, Wi-Fi, 4K/8K et formats créateurs déjà inclus. Passez à Pro (25 $/an) pour supprimer publicité et filigrane.",
    adSpaceCta: "Passer à Pro — 25 $/an",
    toastUsbTitle: "Connecté par câble USB",
    toastUsbSub: "Connexion ADB gratuite basse latence",
    toastWifiTitle: "Connecté en Wi-Fi",
    toastWifiSub: "Réseau local",
    toastOffTitle: "Téléphone déconnecté",
    toastOffSub: "Reconnectez-vous en USB ou Wi-Fi à tout moment.",
    formatSubs: {
      auto: "Téléphone",
      "9:16": "TikTok / Reels",
      "16:9": "YouTube / PC",
      "4:5": "Instagram",
      "1:1": "Carré",
    },
  },
};

export function getStrings(lang: LangCode): DesktopStrings {
  return DICT[lang] ?? DICT.es;
}
