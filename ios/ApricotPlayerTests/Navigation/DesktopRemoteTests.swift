import CryptoKit
import Foundation
import Network
import Synchronization
import Testing
@testable import ApricotPlayer

struct DesktopRemoteTests {
    /// `phone_remote.rs` checks the same value.
    @Test func computerDerivesTheSameKey() throws {
        let code = try #require(RemoteCode("abcd-EFGH jkmn"))
        let key = try #require(code.key())
        let hex = key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        #expect(hex == "70a604627ee8346ba890834a97f009995a2ccdb1104e7ca6821e5cc1bc23119a")
        #expect(RemoteCode("ABCD-EFGH-JKM") == nil)
        #expect(RemoteCode("ABCD-EFGH-JKM0") == nil)
    }

    @Test func typedAddressMayHaveAPort() {
        #expect(RemoteFinder.endpoint(" 192.168.1.5 ") == .hostPort(host: "192.168.1.5", port: 48631))
        #expect(RemoteFinder.endpoint("192.168.1.5:50000") == .hostPort(host: "192.168.1.5", port: 50000))
        #expect(RemoteFinder.endpoint("192.168.1.5:x") == nil)
        #expect(RemoteFinder.endpoint("example.org") == nil)
    }

    /// A computer that loses the first packet and restarts, so the first stamp is old.
    @Test func commandIsRepeatedWithTheNewStampUntilItRuns() async throws {
        let key = SymmetricKey(data: Data(repeating: 7, count: 32))
        let computer = try FakeComputer(key: key)
        let link = RemoteLink(to: try await computer.start(), key: key)
        await link.start()
        let status = try #require(await link.ask(.status))
        #expect(status.playing?.title == "Pesem")
        computer.stamp.withLock { $0 = "new" }
        let answer = try #require(await link.ask(.seek(42)))
        #expect(answer.accepted)
        #expect(computer.ran.withLock { $0 } == ["seek_to 42.0"])
        await link.close()
        computer.stop()
    }

    /// The screen starts a new run before the old one ends, for example when the app returns.
    @MainActor @Test(.timeLimit(.minutes(1))) func endedRunLeavesTheNewConnectionAlone() async throws {
        let code = try #require(RemoteCode("ABCD-EFGH-JKMN"))
        let computer = try FakeComputer(key: try #require(code.key()))
        guard case .hostPort(_, let port) = try await computer.start() else { return }
        let session = RemoteSession(secrets: MemorySecretStore())
        #expect(session.pair(code: "ABCD-EFGH-JKMN", address: "127.0.0.1:\(port)"))
        let old = Task { await session.follow() }
        while session.phase != .connected { try await Task.sleep(for: .milliseconds(20)) }
        let new = Task { await session.follow() }
        // The new run has its connection once the computer answered it a second time.
        while computer.connections.withLock({ $0.count < 2 || $0[1] < 2 }) { try await Task.sleep(for: .milliseconds(20)) }
        old.cancel()
        await old.value
        await session.send(.pause)
        while computer.ran.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(computer.ran.withLock { $0 } == ["pause 0.0"])
        #expect(session.phase == .connected)
        new.cancel()
        await new.value
        computer.stop()
    }

    @Test func newerCommandReplacesOneThatWaits() {
        let commands: [DesktopCommand] = [.jump(30), .pause, .next, .jump(30), .jump(-10), .play]
        #expect(commands.reduce([]) { $1.added(to: $0) } == [.jump(30), .next, .jump(20), .play])
        #expect(DesktopCommand.seek(5).added(to: [.jump(30), .play, .seek(9)]) == [.play, .seek(5)])
    }
}

/// The receiver of `phone_remote.rs`, as far as the phone can tell.
private final class FakeComputer: Sendable {
    let stamp = Mutex("old")
    let ran = Mutex<[String]>([])
    /// Answers sent to each connection, in the order they were opened.
    let connections = Mutex<[Int]>([])
    private let lost = Mutex(false)
    private let listener: NWListener
    private let key: SymmetricKey

    init(key: SymmetricKey) throws {
        self.key = key
        listener = try NWListener(using: .udp, on: .any)
    }

    func start() async throws -> NWEndpoint {
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: .global())
            let number = connections.withLock { $0.append(0); return $0.count - 1 }
            receive(connection, number)
        }
        let (ports, sink) = AsyncStream<NWEndpoint.Port>.makeStream()
        listener.stateUpdateHandler = { [listener] state in
            if case .ready = state, let port = listener.port { sink.yield(port) }
        }
        listener.start(queue: .global())
        for await port in ports { return .hostPort(host: "127.0.0.1", port: port) }
        throw CancellationError()
    }

    func stop() { listener.cancel() }

    private func receive(_ connection: NWConnection, _ number: Int) {
        connection.receiveMessage { [self] data, _, _, error in
            if let data, let answer = answer(data) {
                connection.send(content: answer, completion: .idempotent)
                connections.withLock { $0[number] += 1 }
            }
            if error == nil { receive(connection, number) }
        }
    }

    private func answer(_ packet: Data) -> Data? {
        let isFirst = lost.withLock { lost in defer { lost = true }; return !lost }
        guard !isFirst, packet.starts(with: Data("AP2".utf8)),
              let box = try? ChaChaPoly.SealedBox(combined: Data(packet.dropFirst(3))),
              let body = try? ChaChaPoly.open(box, using: key, authenticating: Data("ApricotPlayer remote v2 phone".utf8)),
              let request = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let id = request["id"] as? String, let command = request["command"] as? String else { return nil }
        let stamp = stamp.withLock { $0 }
        let accepted = command == "status" || request["stamp"] as? String == stamp
        if accepted, command != "status" { ran.withLock { $0.append("\(command) \(request["seconds"] as? Double ?? 0)") } }
        let reply = """
        {"id":"\(id)","stamp":"\(stamp)","accepted":\(accepted),"computer":"Miza",
         "playing":{"title":"Pesem","artist":"","position":3.5,"duration":60,"paused":false}}
        """
        guard let sealed = try? ChaChaPoly.seal(Data(reply.utf8), using: key, authenticating: Data("ApricotPlayer remote v2 computer".utf8)) else { return nil }
        return Data("AP2".utf8) + sealed.combined
    }
}
