import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    private var engine: CameraStreamEngine?
    private var server: StreamHttpServer?
    private let streamPort: UInt16 = 47470

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UIApplication.shared.isIdleTimerDisabled = true
        GeneratedPluginRegistrant.register(with: self)

        if let controller = window?.rootViewController as? FlutterViewController {
            let channel = FlutterMethodChannel(
                name: "com.streamcam.studio/camerax",
                binaryMessenger: controller.binaryMessenger
            )
            let camEngine = CameraStreamEngine(textureRegistry: controller.engine!.textureRegistry)
            let httpServer = StreamHttpServer(port: streamPort, engine: camEngine)
            engine = camEngine
            server = httpServer

            channel.setMethodCallHandler { [weak self] call, result in
                guard let self = self, let cam = self.engine else { return }
                switch call.method {
                case "initCamera":
                    cam.start { outcome in
                        DispatchQueue.main.async {
                            switch outcome {
                            case let .success((texId, caps)):
                                self.server?.start()
                                let payload: [String: Any] = [
                                    "textureId": texId,
                                    "port": Int(self.streamPort),
                                    "wifiIp": self.getWifiIp() ?? "Wi-Fi",
                                    "capabilities": caps,
                                ]
                                result(self.toJson(payload))
                            case let .failure(err):
                                result(FlutterError(code: "IOS_CAM", message: err.localizedDescription, details: nil))
                            }
                        }
                    }
                case "setResolution":
                    let args = call.arguments as? [String: Any]
                    result(self.toJson(cam.requestResolution(args?["resolution"] as? String ?? "1080p")))
                case "setAspectRatio":
                    let args = call.arguments as? [String: Any]
                    result(self.toJson(cam.setAspectRatio(args?["aspectRatio"] as? String ?? "auto")))
                case "rotate90":
                    result(self.toJson(cam.rotate90()))
                case "setZoom":
                    let args = call.arguments as? [String: Any]
                    let z = CGFloat((args?["zoom"] as? Double) ?? 1.0)
                    result(self.toJson(cam.setZoom(z)))
                case "setAudioConfig":
                    let args = call.arguments as? [String: Any]
                    let muted = args?["muted"] as? Bool
                    let gain = (args?["gain"] as? Double).map { Float($0) }
                    result(self.toJson(cam.setAudioConfig(muted: muted, gain: gain)))
                case "switchLens":
                    cam.switchLens { caps in
                        DispatchQueue.main.async { result(self.toJson(caps)) }
                    }
                case "toggleTorch":
                    result(cam.toggleTorch())
                case "getTelemetry":
                    var health = cam.getHealthDict(connectionMode: self.server?.connectionMode ?? "none")
                    health["wifiIp"] = self.getWifiIp() ?? "Wi-Fi"
                    health["port"] = Int(self.streamPort)
                    health["connectedClients"] = cam.activeVideoClientCount()
                    health["clientIp"] = self.server?.lastClientIp ?? ""
                    result(self.toJson(health))
                default:
                    result(FlutterMethodNotImplemented)
                }
            }
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    private func toJson(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    private func getWifiIp() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr {
            for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
                let flags = Int32(ptr.pointee.ifa_flags)
                let addr = ptr.pointee.ifa_addr.pointee
                if (flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK)) == (IFF_UP | IFF_RUNNING),
                   addr.sa_family == UInt8(AF_INET) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(ptr.pointee.ifa_addr, socklen_t(addr.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostname)
                        if String(cString: ptr.pointee.ifa_name) == "en0" {
                            address = ip
                            break
                        }
                        if address == nil { address = ip }
                    }
                }
            }
            freeifaddrs(ifaddr)
        }
        return address
    }
}
