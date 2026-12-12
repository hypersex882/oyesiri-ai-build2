import AVFoundation
import Foundation
import Network

/// Servidor de control local para Atajos/AssistiveTouch.
///
/// Escucha SOLO en 127.0.0.1:18765. El atajo "Obtener contenido de URL" puede
/// activar/desactivar Fluorite sin abrir JARVIS ni sacar al usuario de Free
/// Fire. JARVIS se mantiene vivo en segundo plano con audio silencioso.
final class JarvisControlServer {
    static let port: UInt16 = 18765

    private let queue = DispatchQueue(label: "jarvis.control.server")
    private var listener: NWListener?
    private(set) var isRunning = false
    var onCommand: ((String) -> Void)?

    func start() throws {
        stop()
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = false
        guard let loopback = IPv4Address("127.0.0.1"),
              let port = NWEndpoint.Port(rawValue: Self.port) else {
            throw JarvisControlServerError.badPort
        }
        // No pasar también `on: port`: el puerto ya va en requiredLocalEndpoint
        // y repetirlo provoca Network.NWError 22 (Invalid argument).
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(loopback), port: port)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.isRunning = false
                self?.listener?.cancel()
                self?.listener = nil
            }
        }
        listener.start(queue: queue)
        self.listener = listener
        isRunning = true
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] chunk, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var data = buffer
            if let chunk { data.append(chunk) }
            if let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) ?? ""
                self.route(header: header, connection: connection)
                return
            }
            if isComplete || data.count > 32_768 {
                connection.cancel()
                return
            }
            self.receive(connection, buffer: data)
        }
    }

    private func route(header: String, connection: NWConnection) {
        let firstLine = header.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.components(separatedBy: " ")
        let path = parts.count >= 2 ? parts[1] : "/"
        let command: String?
        switch path {
        case "/patches/activate": command = "patchesActivate"
        case "/patches/deactivate": command = "patchesDeactivate"
        case "/fluorite/activate": command = "activate"
        case "/fluorite/deactivate": command = "deactivate"
        case "/fluorite/prepare": command = "prepare"
        case "/fluorite/status": command = "status"
        default: command = nil
        }
        if let command {
            DispatchQueue.main.async { [weak self] in
                self?.onCommand?(command)
            }
        }
        let ok = command != nil
        let body = ok ? "{\"ok\":true}" : "{\"ok\":false}"
        let response = "HTTP/1.1 \(ok ? 200 : 404) \(ok ? "OK" : "Not Found")\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

enum JarvisControlServerError: LocalizedError {
    case badPort

    var errorDescription: String? {
        switch self {
        case .badPort:
            return "Puerto local no válido"
        }
    }
}

/// Audio silencioso en bucle: mantiene el proceso de JARVIS vivo en segundo
/// plano (UIBackgroundModes: audio) para que el servidor local responda.
final class JarvisControlAudio {
    private var player: AVAudioPlayer?

    func start() {
        guard player == nil else { return }
        guard let url = Bundle.main.url(forResource: "control-silence", withExtension: "wav") else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = -1
        player?.volume = 0
        player?.play()
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
