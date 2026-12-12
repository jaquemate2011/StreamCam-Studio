import AVFoundation
import CoreImage
import Flutter
import UIKit

/// Motor nativo iPhone/iPad (AVFoundation + Metal CIContext + PCM 48kHz)
/// compatible 100% con el mismo protocolo de StreamCam Studio para Windows.
final class CameraStreamEngine: NSObject, FlutterTexture, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let textureRegistry: FlutterTextureRegistry
    private var textureId: Int64 = -1

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.streamcam.ios.session", qos: .userInteractive)
    private let videoQueue = DispatchQueue(label: "com.streamcam.ios.video", qos: .userInteractive)
    private let audioQueue = DispatchQueue(label: "com.streamcam.ios.audio", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var videoDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()

    private let pixelLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?

    private var activeLens: AVCaptureDevice.Position = .back
    private var activeResolutionId: String = "1080p"
    private var activeAspectRatio: String = "auto"
    private var manualRotationDeg: Int = 0
    private var torchEnabled: Bool = false
    private var minZoomRatio: CGFloat = 1.0
    private var maxZoomRatio: CGFloat = 8.0
    private var currentZoomRatio: CGFloat = 1.0

    private var audioMuted: Bool = false
    private var audioGain: Float = 1.0
    private var currentAudioLevel: Float = 0.0
    private var audioPermissionGranted: Bool = false

    private var frameCount = 0
    private var bytesCount: Int64 = 0
    private var lastStatsTime = CFAbsoluteTimeGetCurrent()
    private(set) var currentFps: Float = 0
    private(set) var currentBitrateKbps: Int = 0
    private(set) var currentOutputWidth: Int = 1080
    private(set) var currentOutputHeight: Int = 1920

    private let listenersLock = NSLock()
    private var videoListeners: [UUID: (Data) -> Void] = [:]
    private var audioListeners: [UUID: (Data) -> Void] = [:]

    init(textureRegistry: FlutterTextureRegistry) {
        self.textureRegistry = textureRegistry
        super.init()
    }

    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        pixelLock.lock()
        defer { pixelLock.unlock() }
        guard let pb = latestPixelBuffer else { return nil }
        return Unmanaged.passRetained(pb)
    }

    func addVideoListener(_ cb: @escaping (Data) -> Void) -> UUID {
        let id = UUID()
        listenersLock.lock()
        videoListeners[id] = cb
        listenersLock.unlock()
        return id
    }

    func removeVideoListener(_ id: UUID) {
        listenersLock.lock()
        videoListeners.removeValue(forKey: id)
        listenersLock.unlock()
    }

    func addAudioListener(_ cb: @escaping (Data) -> Void) -> UUID {
        let id = UUID()
        listenersLock.lock()
        audioListeners[id] = cb
        listenersLock.unlock()
        return id
    }

    func removeAudioListener(_ id: UUID) {
        listenersLock.lock()
        audioListeners.removeValue(forKey: id)
        listenersLock.unlock()
    }

    func activeVideoClientCount() -> Int {
        listenersLock.lock()
        defer { listenersLock.unlock() }
        return videoListeners.count
    }

    func start(completion: @escaping (Result<(Int64, [String: Any]), Error>) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                completion(.failure(NSError(domain: "StreamCam", code: 1, userInfo: [NSLocalizedDescriptionKey: "Permiso de cámara denegado en iPhone."])))
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { micOk in
                self.audioPermissionGranted = micOk
                self.sessionQueue.async {
                    if self.textureId < 0 {
                        self.textureId = self.textureRegistry.register(self)
                    }
                    self.configureSession()
                    if !self.session.isRunning {
                        self.session.startRunning()
                    }
                    completion(.success((self.textureId, self.getCapabilitiesDict())))
                }
            }
        }
    }

    private func bestDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera,
        ]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position)
        return discovery.devices.first ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let existing = videoInput { session.removeInput(existing) }
        if let existingAudio = audioInput { session.removeInput(existingAudio) }

        guard let device = bestDevice(for: activeLens),
              let vInput = try? AVCaptureDeviceInput(device: device) else { return }

        videoDevice = device
        videoInput = vInput

        let targetPreset: AVCaptureSession.Preset
        switch activeResolutionId {
        case "720p": targetPreset = .hd1280x720
        case "4k": targetPreset = device.supportsSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        default: targetPreset = .hd1920x1080
        }
        if session.canSetSessionPreset(targetPreset) {
            session.sessionPreset = targetPreset
        }

        if session.canAddInput(vInput) {
            session.addInput(vInput)
        }

        if audioPermissionGranted,
           let mic = AVCaptureDevice.default(for: .audio),
           let aInput = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(aInput) {
            audioInput = aInput
            session.addInput(aInput)
        }

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if !session.outputs.contains(videoOutput) && session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

        if let conn = videoOutput.connection(with: .video) {
            if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
        }

        audioOutput.setSampleBufferDelegate(self, queue: audioQueue)
        if !session.outputs.contains(audioOutput) && session.canAddOutput(audioOutput) {
            session.addOutput(audioOutput)
        }

        // Rango real de zoom (soporta 0.5x Ultra Wide en iPhone Pro/13/14/15/16)
        minZoomRatio = max(0.5, device.minAvailableVideoZoomFactor)
        maxZoomRatio = min(10.0, device.maxAvailableVideoZoomFactor)
        currentZoomRatio = min(max(currentZoomRatio, minZoomRatio), maxZoomRatio)
        try? device.lockForConfiguration()
        device.videoZoomFactor = currentZoomRatio
        device.unlockForConfiguration()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            pixelLock.lock()
            latestPixelBuffer = pixelBuffer
            pixelLock.unlock()
            if textureId >= 0 {
                textureRegistry.textureFrameAvailable(textureId)
            }

            listenersLock.lock()
            let targets = Array(videoListeners.values)
            listenersLock.unlock()
            guard !targets.isEmpty else { return }

            var ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            if manualRotationDeg != 0 {
                let rad = -CGFloat(manualRotationDeg) * .pi / 180.0
                ciImage = ciImage.transformed(by: CGAffineTransform(rotationAngle: rad))
                ciImage = ciImage.transformed(by: CGAffineTransform(translationX: -ciImage.extent.origin.x, y: -ciImage.extent.origin.y))
            }

            let cropped = cropImage(ciImage, ratioId: activeAspectRatio)
            currentOutputWidth = Int(cropped.extent.width)
            currentOutputHeight = Int(cropped.extent.height)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            if let jpegData = ciContext.jpegRepresentation(of: cropped, colorSpace: colorSpace, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.74]) {
                updateVideoStats(bytes: jpegData.count)
                for cb in targets { cb(jpegData) }
            }
        } else if output === audioOutput {
            processAudioBuffer(sampleBuffer)
        }
    }

    private func cropImage(_ image: CIImage, ratioId: String) -> CIImage {
        let w = image.extent.width
        let h = image.extent.height
        let target: CGFloat
        switch ratioId {
        case "9:16": target = 9.0 / 16.0
        case "16:9": target = 16.0 / 9.0
        case "4:5": target = 4.0 / 5.0
        case "1:1": target = 1.0
        default: return image
        }
        var cw = w
        var ch = h
        if w / h > target {
            cw = floor((h * target) / 2.0) * 2.0
        } else {
            ch = floor((w / target) / 2.0) * 2.0
        }
        let cx = image.extent.origin.x + (w - cw) / 2.0
        let cy = image.extent.origin.y + (h - ch) / 2.0
        return image.cropped(to: CGRect(x: cx, y: cy, width: cw, height: ch))
    }

    private func processAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
        guard status == kCMBlockBufferNoErr, let ptr = dataPointer, length > 1 else { return }

        var outData = Data(count: length)
        if audioMuted {
            currentAudioLevel = 0
        } else {
            let sampleCount = length / 2
            var sumSq: Double = 0
            outData.withUnsafeMutableBytes { outRaw in
                let dst = outRaw.bindMemory(to: Int16.self)
                let src = UnsafeRawPointer(ptr).bindMemory(to: Int16.self, capacity: sampleCount)
                let g = Double(audioGain)
                for i in 0..<sampleCount {
                    let scaled = max(-32768.0, min(32767.0, Double(src[i]) * g))
                    let s = Int16(scaled)
                    dst[i] = s
                    let norm = abs(Double(s)) / 32768.0
                    sumSq += norm * norm
                }
            }
            let rms = sampleCount > 0 ? Float(sqrt(sumSq / Double(sampleCount))) : 0
            currentAudioLevel = min(1.0, rms * 3.2)
        }

        listenersLock.lock()
        let targets = Array(audioListeners.values)
        listenersLock.unlock()
        for cb in targets { cb(outData) }
    }

    private func updateVideoStats(bytes: Int) {
        frameCount += 1
        bytesCount += Int64(bytes)
        let now = CFAbsoluteTimeGetCurrent()
        let dt = now - lastStatsTime
        if dt >= 1.0 {
            currentFps = Float(Double(frameCount) / dt)
            currentBitrateKbps = Int((Double(bytesCount) * 8.0) / (dt * 1000.0))
            frameCount = 0
            bytesCount = 0
            lastStatsTime = now
        }
    }

    func requestResolution(_ id: String) -> [String: Any] {
        let supports4k = videoDevice?.supportsSessionPreset(.hd4K3840x2160) ?? false
        let supported = (id == "720p" || id == "1080p" || (id == "4k" && supports4k))
        if !supported {
            let label = id == "4k" ? "4K" : (id == "8k" ? "8K" : id.uppercased())
            return [
                "applied": false,
                "activeResolution": activeResolutionId,
                "streamInterrupted": false,
                "noticeTitle": "\(label) no está disponible en este iPhone",
                "noticeMessage": "Este iPhone admite video continuo hasta \(supports4k ? "4K (3840×2160)" : "1080p Full HD"). Tu video continúa fluido sin interrupciones.",
                "requirements": [
                    "Cámara compatible con video continuo \(label)",
                    "Conexión USB de alta velocidad o Wi-Fi 5/6 estable",
                ],
            ]
        }
        if activeResolutionId != id {
            activeResolutionId = id
            sessionQueue.async { self.configureSession() }
        }
        return [
            "applied": true,
            "activeResolution": activeResolutionId,
            "streamInterrupted": false,
            "requirements": [],
        ]
    }

    func setAspectRatio(_ ratio: String) -> [String: Any] {
        let valid = Set(["auto", "9:16", "16:9", "4:5", "1:1"])
        if valid.contains(ratio.lowercased()) {
            activeAspectRatio = ratio.lowercased()
        }
        return ["activeAspectRatio": activeAspectRatio, "manualRotation": manualRotationDeg]
    }

    func rotate90() -> [String: Any] {
        manualRotationDeg = (manualRotationDeg + 90) % 360
        return ["activeAspectRatio": activeAspectRatio, "manualRotation": manualRotationDeg]
    }

    func setZoom(_ value: CGFloat) -> [String: Any] {
        let clamped = min(max(value, minZoomRatio), maxZoomRatio)
        currentZoomRatio = clamped
        sessionQueue.async {
            guard let dev = self.videoDevice else { return }
            try? dev.lockForConfiguration()
            dev.videoZoomFactor = clamped
            dev.unlockForConfiguration()
        }
        return ["minZoom": Double(minZoomRatio), "maxZoom": Double(maxZoomRatio), "zoomRatio": Double(currentZoomRatio)]
    }

    func setAudioConfig(muted: Bool?, gain: Float?) -> [String: Any] {
        if let m = muted { audioMuted = m }
        if let g = gain { audioGain = min(max(g, 0.0), 2.5) }
        return getAudioStatusDict()
    }

    func switchLens(completion: @escaping ([String: Any]) -> Void) {
        activeLens = activeLens == .back ? .front : .back
        sessionQueue.async {
            self.configureSession()
            completion(self.getCapabilitiesDict())
        }
    }

    func toggleTorch() -> Bool {
        guard let dev = videoDevice, dev.hasTorch else { return false }
        torchEnabled.toggle()
        try? dev.lockForConfiguration()
        dev.torchMode = torchEnabled ? .on : .off
        dev.unlockForConfiguration()
        return torchEnabled
    }

    func getAudioStatusDict() -> [String: Any] {
        return [
            "available": audioPermissionGranted,
            "active": session.isRunning && audioPermissionGranted,
            "muted": audioMuted,
            "gain": Double(audioGain),
            "level": Double(currentAudioLevel),
            "sampleRate": 48000,
            "channels": 1,
        ]
    }

    func getCapabilitiesDict() -> [String: Any] {
        let supports4k = videoDevice?.supportsSessionPreset(.hd4K3840x2160) ?? false
        let model = UIDevice.current.model
        let iosVer = UIDevice.current.systemVersion
        return [
            "deviceModel": UIDevice.current.name,
            "manufacturer": "Apple",
            "androidVersion": "iOS \(iosVer)",
            "activeLens": activeLens == .back ? "back" : "front",
            "activeResolution": activeResolutionId,
            "activeAspectRatio": activeAspectRatio,
            "manualRotation": manualRotationDeg,
            "minZoom": Double(minZoomRatio),
            "maxZoom": Double(maxZoomRatio),
            "zoomRatio": Double(currentZoomRatio),
            "maxSensorVideoResolution": supports4k ? "3840×2160" : "1920×1080",
            "torchAvailable": videoDevice?.hasTorch ?? false,
            "torchEnabled": torchEnabled,
            "audio": getAudioStatusDict(),
            "resolutions": [
                ["id": "720p", "label": "720p HD", "width": 1280, "height": 720, "supported": true, "maxFps": 60, "requiresHighSpeedUsb": false],
                ["id": "1080p", "label": "1080p Full HD", "width": 1920, "height": 1080, "supported": true, "maxFps": 60, "requiresHighSpeedUsb": false],
                ["id": "4k", "label": "4K", "width": 3840, "height": 2160, "supported": supports4k, "maxFps": 30, "requiresHighSpeedUsb": true],
                ["id": "8k", "label": "8K", "width": 7680, "height": 4320, "supported": false, "maxFps": 24, "requiresHighSpeedUsb": true, "unsupportedReason": "Este \(model) no soporta transmisión continua en 8K."],
            ],
        ]
    }

    func getHealthDict(connectionMode: String) -> [String: Any] {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let batt = UIDevice.current.batteryLevel >= 0 ? Int(UIDevice.current.batteryLevel * 100) : 100
        return [
            "fps": Double(currentFps),
            "bitrateKbps": currentBitrateKbps,
            "batteryPct": batt,
            "activeResolution": activeResolutionId,
            "activeAspectRatio": activeAspectRatio,
            "manualRotation": manualRotationDeg,
            "outputWidth": currentOutputWidth,
            "outputHeight": currentOutputHeight,
            "minZoom": Double(minZoomRatio),
            "maxZoom": Double(maxZoomRatio),
            "zoomRatio": Double(currentZoomRatio),
            "connectionMode": connectionMode,
            "audioMuted": audioMuted,
            "audioGain": Double(audioGain),
            "audioLevel": Double(currentAudioLevel),
            "audioAvailable": audioPermissionGranted,
            "activeLens": activeLens == .back ? "back" : "front",
            "latencyMs": 0,
        ]
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}
