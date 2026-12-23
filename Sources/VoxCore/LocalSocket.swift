import Foundation
import os

/// The Unix socket between the `vox` command and the app. Only this user's programs can connect.
public enum LocalSocket {
    public static let standardPath = URL.applicationSupportDirectory.appending(path: "Vox/vox.sock").path
    static let maxMessage = 256 * 1024

    static func open() throws -> Int32 {
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { throw POSIXError.last }
        _ = fcntl(socket, F_SETFD, FD_CLOEXEC)
        // Writing to a closed connection returns an error instead of ending the process.
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return socket
    }

    static func withAddress<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func connect(to path: String) throws -> Int32 {
        let socket = try open()
        do {
            guard try withAddress(path, { Darwin.connect(socket, $0, $1) }) == 0 else { throw POSIXError.last }
            return socket
        } catch {
            close(socket)
            throw error
        }
    }

    static func setTimeout(_ seconds: Int, on socket: Int32) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    static func readLine(from socket: Int32) throws -> Data {
        var line = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = recv(socket, &buffer, buffer.count, 0)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw count == 0 ? POSIXError(.ECONNRESET) : POSIXError.last }
            if let end = buffer[..<count].firstIndex(of: UInt8(ascii: "\n")) { return line + buffer[..<end] }
            line += buffer[..<count]
            guard line.count <= maxMessage else { throw POSIXError(.EMSGSIZE) }
        }
    }

    static func writeLine(_ data: Data, to socket: Int32) throws {
        try (data + [UInt8(ascii: "\n")]).withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.send(socket, bytes.baseAddress! + sent, bytes.count - sent, 0)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw POSIXError.last }
                sent += count
            }
        }
    }

    /// Sends one request to the app and waits for the reply. Blocks, so only for the command line.
    public static func send(_ request: CLIRequest, to path: String = standardPath, timeout: Int) -> CLIReply {
        do {
            let socket = try connect(to: path)
            defer { close(socket) }
            setTimeout(timeout, on: socket)
            try writeLine(JSONEncoder().encode(request), to: socket)
            return try JSONDecoder().decode(CLIReply.self, from: readLine(from: socket))
        } catch let error as POSIXError {
            return switch error.code {
            case .ENOENT, .ECONNREFUSED: .failure(.notRunning, "Vox isn't running. Open it with: open -a Vox")
            case .EPERM, .EACCES: .failure(.notAllowed, "Not allowed to reach Vox. A sandbox may be blocking \(path)")
            case .EAGAIN: .failure(.timeout, "No reply within \(timeout) seconds")
            default: .failure(.failed, "Lost the connection to Vox")
            }
        } catch {
            return .failure(.failed, "Vox sent a reply this version of vox can't read. Install the command again from Vox's Settings")
        }
    }
}

/// Answers `vox` commands. Each connection is handled on its own, so a slow one does not hold up the others.
public final class SocketServer: Sendable {
    public typealias Handler = @Sendable (CLIRequest) async -> CLIReply
    private static let maxConnections = 16

    private let path: String
    private let handler: Handler
    private let source: any DispatchSourceRead
    private let connections = OSAllocatedUnfairLock(initialState: 0)

    /// Fails if another copy of Vox is already listening.
    public init(path: String = LocalSocket.standardPath, handler: @escaping Handler) throws {
        let folder = URL(filePath: path).deletingLastPathComponent().path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard chmod(folder, 0o700) == 0 else { throw POSIXError.last }
        if let other = try? LocalSocket.connect(to: path) {
            close(other)
            throw POSIXError(.EADDRINUSE)
        }
        // Left behind by a copy that did not quit normally. Only ever remove a socket.
        var info = stat()
        if lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK { unlink(path) }

        let listener = try LocalSocket.open()
        do {
            guard try LocalSocket.withAddress(path, { bind(listener, $0, $1) }) == 0, chmod(path, 0o600) == 0,
                  fcntl(listener, F_SETFL, O_NONBLOCK) == 0, listen(listener, 16) == 0 else { throw POSIXError.last }
        } catch {
            close(listener)
            throw error
        }
        self.path = path
        self.handler = handler
        source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .init(label: "vox.socket"))
        source.setCancelHandler { close(listener) }
        source.setEventHandler { [weak self] in
            while true {
                let client = accept(listener, nil, nil)
                guard client >= 0 else { return }
                if let self { accepted(client) } else { close(client) }
            }
        }
        source.activate()
    }

    deinit { source.cancel() }

    public func stop() {
        source.cancel()
        unlink(path)
    }

    private func accepted(_ client: Int32) {
        var user = uid_t(), group = gid_t()
        let isFull = connections.withLock { count in
            count += 1
            return count > Self.maxConnections
        }
        guard !isFull, getpeereid(client, &user, &group) == 0, user == getuid() else { return finish(client) }
        // Accepted sockets copy the listener's settings, and this one should wait.
        _ = fcntl(client, F_SETFL, 0)
        _ = fcntl(client, F_SETFD, FD_CLOEXEC)
        LocalSocket.setTimeout(5, on: client)
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            guard let line = try? LocalSocket.readLine(from: client) else { return finish(client) }
            let work = Task { await answer(line) }
            let (ended, end) = AsyncStream.makeStream(of: Never.self)
            // The client sends nothing more, so anything to read means it has gone. Its question goes with it.
            let gone = DispatchSource.makeReadSource(fileDescriptor: client, queue: .global(qos: .utility))
            gone.setEventHandler {
                work.cancel()
                gone.cancel()
            }
            gone.setCancelHandler { end.finish() }
            gone.activate()
            Task {
                let reply = await work.value
                gone.cancel()
                // Only close the connection once nothing is watching it.
                for await _ in ended {}
                if let data = try? JSONEncoder().encode(reply) { try? LocalSocket.writeLine(data, to: client) }
                finish(client)
            }
        }
    }

    private func finish(_ client: Int32) {
        close(client)
        connections.withLock { $0 -= 1 }
    }

    private func answer(_ line: Data) async -> CLIReply {
        struct Header: Decodable { let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: line), header.version == CLIRequest.version,
              let request = try? JSONDecoder().decode(CLIRequest.self, from: line) else {
            return .failure(.usage, "This version of vox does not match the app. Install the command again from Vox's Settings")
        }
        var reply = await handler(request)
        reply.id = request.id
        return reply
    }
}

private extension POSIXError {
    static var last: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
