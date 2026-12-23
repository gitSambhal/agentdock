import AgentDockShared
import Foundation

/// Accepts hook connections on a Unix socket. Each connection carries one request.
final class Server {
    private static let maxRequestBytes = 32 << 20
    private let store: RequestStore

    init(store: RequestStore) { self.store = store }

    func start(path: String = Wire.socketPath) -> Bool {
        signal(SIGPIPE, SIG_IGN)
        // Only this user can enter the folder, so only this user can reach the socket.
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard chmod(folder, 0o700) == 0 else { return false }
        unlink(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0, Wire.withAddress(path, { bind(listener, $0, $1) }), listen(listener, 16) == 0
        else { return false }
        Thread.detachNewThread { [self] in
            while true {
                let fd = accept(listener, nil, nil)
                if fd >= 0 {
                    Thread.detachNewThread { self.serve(Connection(fd: fd)) }
                } else if errno != EINTR {
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }
        }
        return true
    }

    private func serve(_ connection: Connection) {
        defer { connection.close() }
        var data = Data()
        while data.last != 0x0A {
            guard data.count < Self.maxRequestBytes, let chunk = connection.read() else { return }
            data.append(chunk)
        }
        guard let request = Request(json: data) else { return }
        // The hook does not wait for this one, so the card stays when the connection closes.
        if request.isFinished { UserDefaults.standard.set(true, forKey: "stopHookSeen") }
        guard !request.isFinished else { return DispatchQueue.main.async { [store] in store.addFinished(request) } }
        DispatchQueue.main.async { [store] in store.add(request) { connection.send($0) } }
        while connection.read() != nil {}
        DispatchQueue.main.async { [store] in store.drop(request.id) }
    }
}

/// The lock keeps a late reply from going to a closed, reused file descriptor.
private final class Connection {
    private let fd: Int32
    private let lock = NSLock()
    private var isOpen = true

    init(fd: Int32) { self.fd = fd }

    func read() -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n > 0 { return Data(buffer[0..<n]) }
            if n < 0 && errno == EINTR { continue }
            return nil
        }
    }

    func send(_ decision: Decision) {
        guard let line = try? JSONEncoder().encode(decision) else { return }
        lock.withLock { if isOpen { _ = Wire.writeAll(fd, line + Data([0x0A])) } }
    }

    func close() {
        lock.withLock { isOpen = false; _ = Darwin.close(fd) }
    }
}
