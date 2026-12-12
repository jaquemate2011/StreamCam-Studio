class AspectFormatOption {
  final String id; // "auto" | "9:16" | "16:9" | "4:5" | "1:1"
  final String title;
  final String subtitle;
  final double? ratio;

  const AspectFormatOption({
    required this.id,
    required this.title,
    required this.subtitle,
    this.ratio,
  });

  static const List<AspectFormatOption> all = [
    AspectFormatOption(id: 'auto', title: 'Auto', subtitle: 'Teléfono'),
    AspectFormatOption(
      id: '9:16',
      title: '9:16',
      subtitle: 'TikTok / Reels',
      ratio: 9 / 16,
    ),
    AspectFormatOption(
      id: '16:9',
      title: '16:9',
      subtitle: 'YouTube / PC',
      ratio: 16 / 9,
    ),
    AspectFormatOption(
      id: '4:5',
      title: '4:5',
      subtitle: 'Instagram',
      ratio: 4 / 5,
    ),
    AspectFormatOption(
      id: '1:1',
      title: '1:1',
      subtitle: 'Cuadrado',
      ratio: 1.0,
    ),
  ];
}

class ResolutionCapability {
  final String id;
  final String label;
  final int width;
  final int height;
  final bool supported;
  final int maxFps;
  final bool requiresHighSpeedUsb;
  final String? unsupportedReason;

  const ResolutionCapability({
    required this.id,
    required this.label,
    required this.width,
    required this.height,
    required this.supported,
    required this.maxFps,
    required this.requiresHighSpeedUsb,
    this.unsupportedReason,
  });

  factory ResolutionCapability.fromJson(Map<String, dynamic> json) {
    return ResolutionCapability(
      id: json['id'] as String? ?? '1080p',
      label: json['label'] as String? ?? '1080p Full HD',
      width: (json['width'] as num?)?.toInt() ?? 1920,
      height: (json['height'] as num?)?.toInt() ?? 1080,
      supported: json['supported'] as bool? ?? false,
      maxFps: (json['maxFps'] as num?)?.toInt() ?? 30,
      requiresHighSpeedUsb: json['requiresHighSpeedUsb'] as bool? ?? false,
      unsupportedReason: json['unsupportedReason'] as String?,
    );
  }
}

class DeviceCapabilities {
  final String deviceModel;
  final String manufacturer;
  final String androidVersion;
  final String activeLens;
  final String activeResolution;
  final String activeAspectRatio;
  final int manualRotation;
  final double minZoom;
  final double maxZoom;
  final double zoomRatio;
  final String maxSensorVideoResolution;
  final bool torchAvailable;
  final bool torchEnabled;
  final List<ResolutionCapability> resolutions;

  const DeviceCapabilities({
    required this.deviceModel,
    required this.manufacturer,
    required this.androidVersion,
    required this.activeLens,
    required this.activeResolution,
    required this.activeAspectRatio,
    required this.manualRotation,
    required this.minZoom,
    required this.maxZoom,
    required this.zoomRatio,
    required this.maxSensorVideoResolution,
    required this.torchAvailable,
    required this.torchEnabled,
    required this.resolutions,
  });

  DeviceCapabilities copyWith({
    String? activeResolution,
    String? activeAspectRatio,
    int? manualRotation,
    double? minZoom,
    double? maxZoom,
    double? zoomRatio,
    bool? torchEnabled,
  }) {
    return DeviceCapabilities(
      deviceModel: deviceModel,
      manufacturer: manufacturer,
      androidVersion: androidVersion,
      activeLens: activeLens,
      activeResolution: activeResolution ?? this.activeResolution,
      activeAspectRatio: activeAspectRatio ?? this.activeAspectRatio,
      manualRotation: manualRotation ?? this.manualRotation,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      zoomRatio: zoomRatio ?? this.zoomRatio,
      maxSensorVideoResolution: maxSensorVideoResolution,
      torchAvailable: torchAvailable,
      torchEnabled: torchEnabled ?? this.torchEnabled,
      resolutions: resolutions,
    );
  }

  factory DeviceCapabilities.fromJson(Map<String, dynamic> json) {
    final list = (json['resolutions'] as List<dynamic>? ?? [])
        .map((e) => ResolutionCapability.fromJson(e as Map<String, dynamic>))
        .toList();
    return DeviceCapabilities(
      deviceModel: json['deviceModel'] as String? ?? 'Android',
      manufacturer: json['manufacturer'] as String? ?? 'Android',
      androidVersion: json['androidVersion'] as String? ?? '',
      activeLens: json['activeLens'] as String? ?? 'back',
      activeResolution: json['activeResolution'] as String? ?? '1080p',
      activeAspectRatio: json['activeAspectRatio'] as String? ?? 'auto',
      manualRotation: (json['manualRotation'] as num?)?.toInt() ?? 0,
      minZoom: (json['minZoom'] as num?)?.toDouble() ?? 1.0,
      maxZoom: (json['maxZoom'] as num?)?.toDouble() ?? 8.0,
      zoomRatio: (json['zoomRatio'] as num?)?.toDouble() ?? 1.0,
      maxSensorVideoResolution:
          json['maxSensorVideoResolution'] as String? ?? '1920×1080',
      torchAvailable: json['torchAvailable'] as bool? ?? false,
      torchEnabled: json['torchEnabled'] as bool? ?? false,
      resolutions: list.isEmpty ? defaultResolutions : list,
    );
  }

  static const List<ResolutionCapability> defaultResolutions = [
    ResolutionCapability(
      id: '720p',
      label: '720p HD',
      width: 1280,
      height: 720,
      supported: true,
      maxFps: 60,
      requiresHighSpeedUsb: false,
    ),
    ResolutionCapability(
      id: '1080p',
      label: '1080p Full HD',
      width: 1920,
      height: 1080,
      supported: true,
      maxFps: 60,
      requiresHighSpeedUsb: false,
    ),
    ResolutionCapability(
      id: '4k',
      label: '4K',
      width: 3840,
      height: 2160,
      supported: false,
      maxFps: 30,
      requiresHighSpeedUsb: true,
    ),
    ResolutionCapability(
      id: '8k',
      label: '8K',
      width: 7680,
      height: 4320,
      supported: false,
      maxFps: 24,
      requiresHighSpeedUsb: true,
    ),
  ];
}

class CameraInitPayload {
  final int textureId;
  final int port;
  final String wifiIp;
  final DeviceCapabilities capabilities;

  const CameraInitPayload({
    required this.textureId,
    required this.port,
    required this.wifiIp,
    required this.capabilities,
  });

  factory CameraInitPayload.fromJson(Map<String, dynamic> json) {
    return CameraInitPayload(
      textureId: (json['textureId'] as num?)?.toInt() ?? -1,
      port: (json['port'] as num?)?.toInt() ?? 47470,
      wifiIp: json['wifiIp'] as String? ?? 'Sin Wi-Fi',
      capabilities: DeviceCapabilities.fromJson(
        json['capabilities'] as Map<String, dynamic>,
      ),
    );
  }
}

class ResolutionChangeResult {
  final bool applied;
  final String activeResolution;
  final bool streamInterrupted;
  final String? noticeTitle;
  final String? noticeMessage;
  final List<String> requirements;

  const ResolutionChangeResult({
    required this.applied,
    required this.activeResolution,
    required this.streamInterrupted,
    this.noticeTitle,
    this.noticeMessage,
    required this.requirements,
  });

  factory ResolutionChangeResult.fromJson(Map<String, dynamic> json) {
    final reqs = (json['requirements'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    return ResolutionChangeResult(
      applied: json['applied'] as bool? ?? false,
      activeResolution: json['activeResolution'] as String? ?? '1080p',
      streamInterrupted: json['streamInterrupted'] as bool? ?? false,
      noticeTitle: json['noticeTitle'] as String?,
      noticeMessage: json['noticeMessage'] as String?,
      requirements: reqs,
    );
  }
}

class FormatState {
  final String activeAspectRatio;
  final int manualRotation;

  const FormatState({
    required this.activeAspectRatio,
    required this.manualRotation,
  });

  factory FormatState.fromJson(Map<String, dynamic> json) {
    return FormatState(
      activeAspectRatio: json['activeAspectRatio'] as String? ?? 'auto',
      manualRotation: (json['manualRotation'] as num?)?.toInt() ?? 0,
    );
  }
}

class ZoomInfo {
  final double minZoom;
  final double maxZoom;
  final double zoomRatio;

  const ZoomInfo({
    required this.minZoom,
    required this.maxZoom,
    required this.zoomRatio,
  });

  factory ZoomInfo.fromJson(Map<String, dynamic> json) {
    return ZoomInfo(
      minZoom: (json['minZoom'] as num?)?.toDouble() ?? 1.0,
      maxZoom: (json['maxZoom'] as num?)?.toDouble() ?? 8.0,
      zoomRatio: (json['zoomRatio'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

class AudioInfo {
  final bool available;
  final bool muted;
  final double gain;
  final double level;

  const AudioInfo({
    required this.available,
    required this.muted,
    required this.gain,
    required this.level,
  });

  factory AudioInfo.fromJson(Map<String, dynamic> json) {
    return AudioInfo(
      available: json['available'] as bool? ?? false,
      muted: json['muted'] as bool? ?? false,
      gain: (json['gain'] as num?)?.toDouble() ?? 1.0,
      level: (json['level'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class TelemetrySnapshot {
  final double fps;
  final int bitrateKbps;
  final int batteryPct;
  final String wifiIp;
  final int port;
  final int connectedClients;
  final String connectionMode; // "usb" | "wifi" | "usb+wifi" | "none"
  final String clientIp;
  final String activeAspectRatio;
  final int manualRotation;
  final int outputWidth;
  final int outputHeight;
  final double minZoom;
  final double maxZoom;
  final double zoomRatio;
  final bool audioMuted;
  final double audioGain;
  final double audioLevel;
  final bool audioAvailable;

  const TelemetrySnapshot({
    required this.fps,
    required this.bitrateKbps,
    required this.batteryPct,
    required this.wifiIp,
    required this.port,
    required this.connectedClients,
    required this.connectionMode,
    required this.clientIp,
    required this.activeAspectRatio,
    required this.manualRotation,
    required this.outputWidth,
    required this.outputHeight,
    required this.minZoom,
    required this.maxZoom,
    required this.zoomRatio,
    required this.audioMuted,
    required this.audioGain,
    required this.audioLevel,
    required this.audioAvailable,
  });

  factory TelemetrySnapshot.fromJson(Map<String, dynamic> json) {
    return TelemetrySnapshot(
      fps: (json['fps'] as num?)?.toDouble() ?? 0.0,
      bitrateKbps: (json['bitrateKbps'] as num?)?.toInt() ?? 0,
      batteryPct: (json['batteryPct'] as num?)?.toInt() ?? 100,
      wifiIp: json['wifiIp'] as String? ?? 'Sin Wi-Fi',
      port: (json['port'] as num?)?.toInt() ?? 47470,
      connectedClients: (json['connectedClients'] as num?)?.toInt() ?? 0,
      connectionMode: json['connectionMode'] as String? ?? 'none',
      clientIp: json['clientIp'] as String? ?? '',
      activeAspectRatio: json['activeAspectRatio'] as String? ?? 'auto',
      manualRotation: (json['manualRotation'] as num?)?.toInt() ?? 0,
      outputWidth: (json['outputWidth'] as num?)?.toInt() ?? 1080,
      outputHeight: (json['outputHeight'] as num?)?.toInt() ?? 1920,
      minZoom: (json['minZoom'] as num?)?.toDouble() ?? 1.0,
      maxZoom: (json['maxZoom'] as num?)?.toDouble() ?? 8.0,
      zoomRatio: (json['zoomRatio'] as num?)?.toDouble() ?? 1.0,
      audioMuted: json['audioMuted'] as bool? ?? false,
      audioGain: (json['audioGain'] as num?)?.toDouble() ?? 1.0,
      audioLevel: (json['audioLevel'] as num?)?.toDouble() ?? 0.0,
      audioAvailable: json['audioAvailable'] as bool? ?? false,
    );
  }
}
