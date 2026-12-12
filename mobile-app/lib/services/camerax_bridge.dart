import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/stream_models.dart';

class CameraXBridge {
  static const MethodChannel _channel =
      MethodChannel('com.streamcam.studio/camerax');

  Future<CameraInitPayload> initCamera() async {
    final raw = await _channel.invokeMethod<String>('initCamera');
    if (raw == null) {
      throw Exception('CameraX no devolvió datos de inicialización.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return CameraInitPayload.fromJson(map);
  }

  Future<ResolutionChangeResult> setResolution(String resolutionId) async {
    final raw = await _channel.invokeMethod<String>(
      'setResolution',
      {'resolution': resolutionId},
    );
    if (raw == null) {
      throw Exception('Sin respuesta al cambiar resolución.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return ResolutionChangeResult.fromJson(map);
  }

  Future<FormatState> setAspectRatio(String aspectRatio) async {
    final raw = await _channel.invokeMethod<String>(
      'setAspectRatio',
      {'aspectRatio': aspectRatio},
    );
    if (raw == null) {
      throw Exception('Sin respuesta al cambiar formato.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return FormatState.fromJson(map);
  }

  Future<FormatState> rotate90() async {
    final raw = await _channel.invokeMethod<String>('rotate90');
    if (raw == null) {
      throw Exception('Sin respuesta al rotar 90°.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return FormatState.fromJson(map);
  }

  Future<ZoomInfo> setZoom(double zoom) async {
    final raw = await _channel.invokeMethod<String>(
      'setZoom',
      {'zoom': zoom},
    );
    if (raw == null) {
      throw Exception('Sin respuesta al ajustar zoom.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return ZoomInfo.fromJson(map);
  }

  Future<AudioInfo> setAudioConfig({bool? muted, double? gain}) async {
    final args = <String, dynamic>{};
    if (muted != null) args['muted'] = muted;
    if (gain != null) args['gain'] = gain;
    final raw = await _channel.invokeMethod<String>('setAudioConfig', args);
    if (raw == null) {
      throw Exception('Sin respuesta al configurar micrófono.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return AudioInfo.fromJson(map);
  }

  Future<DeviceCapabilities> switchLens() async {
    final raw = await _channel.invokeMethod<String>('switchLens');
    if (raw == null) {
      throw Exception('Sin respuesta al cambiar lente.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return DeviceCapabilities.fromJson(map);
  }

  Future<void> setProStatus(bool active) async {
    try {
      await _channel.invokeMethod<bool>('setProStatus', {'active': active});
    } catch (_) {}
  }

  Future<bool> toggleTorch() async {
    final enabled = await _channel.invokeMethod<bool>('toggleTorch');
    return enabled ?? false;
  }

  Future<TelemetrySnapshot> getTelemetry() async {
    final raw = await _channel.invokeMethod<String>('getTelemetry');
    if (raw == null) {
      throw Exception('Sin telemetría disponible.');
    }
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return TelemetrySnapshot.fromJson(map);
  }
}
