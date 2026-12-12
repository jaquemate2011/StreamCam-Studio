import Foundation
import Network
import UIKit

/// Servidor HTTP/MJPEG/PCM + anuncio automático Bonjour mDNS (`_streamcam._tcp`) para iPhone/iPad.
final class StreamHttpServer {
    private let port: UInt16
    private let engine: CameraStreamEngine
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.streamcam.ios.http", qos: .userInteractive)

    private(set) var connectionMode: String = "none"
    private(set) var lastClientIp: String = ""

    init(port: UInt16, engine: CameraStreamEngine) {
        self.port = port
        self.engine = engine
    }

    func start() {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        guard let nwListener = try? NWListener(using: params, on: nwPort) else { return }

        // Publica el servicio Bonjour `_streamcam._tcp` para autodetección inmediata en Windows
        var txt = NWTXTRecord()
        txt["model"] = UIDevice.current.name
        txt["name"] = UIDevice.current.name
        txt["platform"] = "ios"
        nwListener.service = NWListener.Service(
            name: "StreamCam-\(UIDevice.current.name)",
            type: "_streamcam._tcp",
            txtRecord: txt
        )

        nwListener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        nwListener.start(queue: queue)
        listener = nwListener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        if case let .hostPort(host, _) = conn.endpoint {
            let ip = "\(host)"
            let isUsb = ip.contains("127.0.0.1") || ip.contains("::1")
            connectionMode = isUsb ? "usb" : "wifi"
            lastClientIp = isUsb ? "USB" : ip
        }

        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, err in
            guard let self = self, let data = data, err == nil,
                  let text = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }

            let lines = text.components(separatedBy: "\r\n")
            guard let first = lines.first else { conn.cancel(); return }
            let parts = first.split(separator: " ")
            guard parts.count >= 2 else { conn.cancel(); return }

            let method = String(parts[0])
            let path = String(parts[1]).components(separatedBy: "?").first ?? "/"
            let body = text.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
            let bodyJson = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]

            switch (method, path) {
            case ("GET", "/"), ("GET", "/index.html"):
                self.sendHtml(conn)
            case ("GET", "/api/capabilities"):
                self.sendJson(conn, obj: self.engine.getCapabilitiesDict())
            case ("GET", "/api/health"):
                self.sendJson(conn, obj: self.engine.getHealthDict(connectionMode: self.connectionMode))
            case ("POST", "/api/resolution"):
                let res = bodyJson?["resolution"] as? String ?? "1080p"
                self.sendJson(conn, obj: self.engine.requestResolution(res))
            case ("POST", "/api/format"):
                let fmt = bodyJson?["aspectRatio"] as? String ?? "auto"
                self.sendJson(conn, obj: self.engine.setAspectRatio(fmt))
            case ("POST", "/api/rotate"):
                self.sendJson(conn, obj: self.engine.rotate90())
            case ("POST", "/api/camera/zoom"):
                let z = CGFloat((bodyJson?["zoom"] as? Double) ?? 1.0)
                self.sendJson(conn, obj: self.engine.setZoom(z))
            case ("POST", "/api/audio/config"):
                let muted = bodyJson?["muted"] as? Bool
                let gain = (bodyJson?["gain"] as? Double).map { Float($0) }
                self.sendJson(conn, obj: self.engine.setAudioConfig(muted: muted, gain: gain))
            case ("POST", "/api/camera/switch"):
                self.engine.switchLens { caps in self.sendJson(conn, obj: caps) }
            case ("POST", "/api/camera/torch"):
                self.sendJson(conn, obj: ["torchEnabled": self.engine.toggleTorch()])
            case ("GET", "/stream.mjpeg"):
                self.streamMjpeg(conn)
            case ("GET", "/stream.pcm"):
                self.streamPcm(conn)
            default:
                self.sendJson(conn, obj: ["error": "Not found"], status: "404 Not Found")
            }
        }
    }

    private func streamMjpeg(_ conn: NWConnection) {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=streamcamframe\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in })

        var listenerId: UUID?
        listenerId = engine.addVideoListener { jpeg in
            let part = "--streamcamframe\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\n\r\n"
            var packet = Data(part.utf8)
            packet.append(jpeg)
            packet.append(Data("\r\n".utf8))
            conn.send(content: packet, completion: .contentProcessed { err in
                if err != nil, let id = listenerId {
                    self.engine.removeVideoListener(id)
                    conn.cancel()
                }
            })
        }
    }

    private func streamPcm(_ conn: NWConnection) {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nCache-Control: no-cache\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in })

        var listenerId: UUID?
        listenerId = engine.addAudioListener { pcm in
            conn.send(content: pcm, completion: .contentProcessed { err in
                if err != nil, let id = listenerId {
                    self.engine.removeAudioListener(id)
                    conn.cancel()
                }
            })
        }
    }

    private func sendHtml(_ conn: NWConnection) {
        let html = """
        <!doctype html><html lang="es"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width,initial-scale=1"/><title>StreamCam Studio</title><style>body{margin:0;background:#080b11;color:#f1f5f9;font-family:system-ui;display:flex;flex-direction:column;align-items:center;justify-content:center;min-height:100vh;gap:14px}img{max-width:95vw;max-height:75vh;border-radius:14px;border:1px solid rgba(255,255,255,.12)}button{background:#161d2d;color:#fff;border:1px solid rgba(255,255,255,.15);padding:8px 12px;border-radius:8px;cursor:pointer}</style></head><body><h3>StreamCam Studio • Vista Web (iPhone)</h3><img src="/stream.mjpeg"/><div><button onclick="fetch('/api/format',{method:'POST',body:JSON.stringify({aspectRatio:'auto'})})">Auto</button> <button onclick="fetch('/api/format',{method:'POST',body:JSON.stringify({aspectRatio:'9:16'})})">9:16</button> <button onclick="fetch('/api/format',{method:'POST',body:JSON.stringify({aspectRatio:'16:9'})})">16:9</button> <button onclick="fetch('/api/rotate',{method:'POST',body:'{}'})">Rotar 90°</button></div></body></html>
        """
        let data = Data(html.utf8)
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        var resp = Data(headers.utf8)
        resp.append(data)
        conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
    }

    private func sendJson(_ conn: NWConnection, obj: [String: Any], status: String = "200 OK") {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nAccess-Control-Allow-Origin: *\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        var resp = Data(headers.utf8)
        resp.append(data)
        conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
    }
}
