import Darwin
import Foundation
import Network
import Observation

private struct LANAddress: Equatable {
    let name: String
    let host: IPv4Address
    let mask: UInt32

    static func current() -> Self? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return nil }
        defer { freeifaddrs(head) }

        var addresses: [Self] = []
        let requiredFlags = UInt32(IFF_UP | IFF_RUNNING | IFF_BROADCAST)
        var next: UnsafeMutablePointer<ifaddrs>? = head
        while let interface = next?.pointee {
            next = interface.ifa_next
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  interface.ifa_flags & requiredFlags == requiredFlags,
                  let host = ipv4(interface.ifa_addr),
                  let mask = ipv4(interface.ifa_netmask).map(number), mask != 0,
                  isPrivate(number(host)) else { continue }
            addresses.append(Self(name: name, host: host, mask: mask))
        }
        return addresses.first { $0.name == "en0" } ?? addresses.first
    }

    func contains(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(.ipv4(let peer), _) = endpoint else { return false }
        let remote = Self.number(peer)
        return Self.isPrivate(remote) && (remote & mask) == (Self.number(host) & mask)
    }

    private static func ipv4(_ pointer: UnsafePointer<sockaddr>?) -> IPv4Address? {
        guard let pointer, pointer.pointee.sa_family == AF_INET else { return nil }
        let value = UnsafeRawPointer(pointer).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr
        return withUnsafeBytes(of: value) { IPv4Address(Data($0)) }
    }

    private static func number(_ address: IPv4Address) -> UInt32 {
        address.rawValue.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func isPrivate(_ number: UInt32) -> Bool {
        let first = number >> 24
        let firstTwo = number >> 16
        return first == 10 || (0xAC10...0xAC1F).contains(firstTwo) || firstTwo == 0xC0A8 || firstTwo == 0xA9FE
    }
}

@MainActor @Observable
final class LANServer {
    enum Status: Equatable {
        case stopped
        case starting
        case sharing(URL)
        case unavailable(String)
    }

    private(set) var status: Status = .stopped
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var clients: [ObjectIdentifier: NWConnection] = [:]
    @ObservationIgnored private var render: ((PlanDay?, String) -> String)?
    @ObservationIgnored private var binding: LANAddress?

    func start(render: @escaping (PlanDay?, String) -> String) {
        guard listener == nil else { return }
        guard let address = LANAddress.current() else {
            status = .unavailable("请先让 Mac 连接 Wi‑Fi 或有线局域网。")
            return
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(address.host), port: .any)

        do {
            let listener = try NWListener(using: parameters)
            let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let path = "/\(token)/"
            self.listener = listener
            self.render = render
            binding = address
            status = .starting

            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        guard let port = listener.port, port != .any,
                              let url = URL(string: "http://\(address.host):\(port.rawValue)\(path)") else {
                            self.fail("没有取得可用的局域网地址，请重新开启。")
                            return
                        }
                        self.status = .sharing(url)
                    case .waiting(let error), .failed(let error):
                        self.fail("无法开启局域网共享。\(error.localizedDescription)")
                    case .cancelled:
                        self.stop()
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                Task { @MainActor in
                    guard let self, let listener, self.listener === listener else {
                        connection.cancel()
                        return
                    }
                    self.checkAddress()
                    guard address.contains(connection.endpoint),
                          case .sharing(let url) = self.status, let port = url.port else {
                        connection.cancel()
                        return
                    }
                    self.accept(connection, path: path, host: "\(address.host):\(port)")
                }
            }
            let monitor = NWPathMonitor()
            pathMonitor = monitor
            monitor.pathUpdateHandler = { [weak self, weak listener] _ in
                Task { @MainActor in
                    guard let self, let listener, self.listener === listener else { return }
                    self.checkAddress()
                }
            }
            monitor.start(queue: .main)
            listener.start(queue: .main)
        } catch {
            fail("无法开启局域网共享。\(error.localizedDescription)")
        }
    }

    func checkAddress() {
        guard let binding, LANAddress.current() != binding else { return }
        fail("Mac 的局域网连接已变更，共享已停止。连接好后可重新开启。")
    }

    func stop() {
        let oldListener = listener
        listener = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        binding = nil
        render = nil
        oldListener?.cancel()
        for connection in clients.values { connection.cancel() }
        clients.removeAll()
        status = .stopped
    }

    private func fail(_ message: String) {
        stop()
        status = .unavailable(message)
    }

    private func accept(_ connection: NWConnection, path: String, host: String) {
        guard clients.count < 24 else {
            connection.cancel()
            return
        }
        let id = ObjectIdentifier(connection)
        clients[id] = connection
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak connection] in
            guard let self, let connection else { return }
            self.close(connection)
        }
        read(from: connection, path: path, host: host, previous: Data())
    }

    private func read(from connection: NWConnection, path: String, host: String, previous: Data) {
        let remaining = LANHTTP.maximumHeaderSize - previous.count
        connection.receive(minimumIncompleteLength: 1, maximumLength: remaining) { [weak self, weak connection] chunk, _, end, error in
            Task { @MainActor in
                guard let self, let connection, self.clients[ObjectIdentifier(connection)] != nil, let render = self.render
                else { return }
                guard error == nil, let chunk, !chunk.isEmpty else {
                    self.close(connection)
                    return
                }
                var buffer = previous
                buffer.append(chunk)
                if let boundary = buffer.range(of: LANHTTP.endOfHeader) {
                    let response = LANHTTP.response(to: buffer.prefix(upTo: boundary.lowerBound), path: path, host: host) {
                        render($0, path)
                    }
                    self.send(response, on: connection)
                } else if buffer.count >= LANHTTP.maximumHeaderSize {
                    self.send(LANHTTP.tooLarge, on: connection)
                } else if end {
                    self.close(connection)
                } else {
                    self.read(from: connection, path: path, host: host, previous: buffer)
                }
            }
        }
    }

    private func send(_ response: LANHTTP.Response, on connection: NWConnection) {
        connection.send(content: response.data, contentContext: .finalMessage, completion: .contentProcessed { [weak self, weak connection] _ in
            Task { @MainActor in
                guard let connection else { return }
                self?.close(connection)
            }
        })
    }

    private func close(_ connection: NWConnection) {
        clients.removeValue(forKey: ObjectIdentifier(connection))?.cancel()
    }
}
