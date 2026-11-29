/*
 * "Test" on the server row: opens a TCP connection to the PhantomLink
 * server's Arena login port (80) and closes it again. Nothing is sent.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation
import Network

enum ServerStatus: Equatable {
    /** Not tested yet, or the address changed since the last test. */
    case unknown
    case checking(address: String)
    case reachable(address: String, millis: Int)
    case unreachable(address: String, reason: String)
}

final class ServerCheck: ObservableObject {
    static let shared = ServerCheck()
    private static let timeout: TimeInterval = 5

    @Published private(set) var state: ServerStatus = .unknown
    private var connection: NWConnection?
    private var generation = 0
    private let queue = DispatchQueue(label: "de.ngagesdk.phantomkingdom.servercheck")

    func check(_ settings: AppSettings) {
        let host = settings.effectiveHost
        let address = formatAddress(host, Int(arenaPort))
        cancelConnection()
        generation += 1
        let gen = generation
        state = .checking(address: address)

        guard let port = NWEndpoint.Port(rawValue: arenaPort) else { return }
        let params = NWParameters.tcp
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.connectionTimeout = Int(ServerCheck.timeout)
        }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: port, using: params)
        connection = conn
        let started = DispatchTime.now()
        var done = false
        let finish: (ServerStatus) -> Void = { result in
            // called on queue
            if done { return }
            done = true
            conn.cancel()
            DispatchQueue.main.async {
                // Ignore the result if the address changed or a new test started meanwhile.
                guard gen == self.generation else { return }
                if case .reachable(_, let ms) = result {
                    AppLog.i("Server \(address) reachable (\(ms) ms)")
                } else if case .unreachable(_, let reason) = result {
                    AppLog.w("Server \(address) not reachable: \(reason)")
                }
                self.state = result
                self.connection = nil
            }
        }
        conn.stateUpdateHandler = { st in
            switch st {
            case .ready:
                let ms = Int((DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000)
                finish(.reachable(address: address, millis: ms))
            case .waiting(let error), .failed(let error):
                finish(.unreachable(address: address, reason: ServerCheck.reason(error)))
            default:
                break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + ServerCheck.timeout) {
            finish(.unreachable(address: address, reason: "No answer"))
        }
    }

    /** Called when the address changes. */
    func reset() {
        cancelConnection()
        generation += 1
        state = .unknown
    }

    private func cancelConnection() {
        connection?.cancel()
        connection = nil
    }

    static func reason(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return "Connection refused"
            case .ETIMEDOUT: return "No answer"
            case .ENETUNREACH, .EHOSTUNREACH: return "Network unreachable"
            case .ENETDOWN: return "No network connection"
            default: return String(cString: strerror(code.rawValue))
            }
        case .dns:
            return "Unknown address"
        default:
            return error.localizedDescription
        }
    }
}
