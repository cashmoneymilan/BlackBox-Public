import Foundation
import Network

@MainActor
final class BBPlanCallback {
  private var listener: NWListener?
  private var ready: CheckedContinuation<URL, Error>?
  private var timeout: Task<Void, Never>?
  private var connections: [ObjectIdentifier: NWConnection] = [:]
  private var port: UInt16?
  var acceptsCallback: ((URL)->Bool)?
  var onCallback: ((Result<URL, Error>) -> Void)?

  func start() async throws -> URL {
    guard listener == nil else { throw BBPlanFailure(.invalidCallback) }
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let created = try NWListener(using: parameters)
    listener = created
    created.stateUpdateHandler = { @Sendable [weak self] state in
      Task { @MainActor in self?.stateChanged(state) }
    }
    created.newConnectionHandler = { @Sendable [weak self] connection in
      Task { @MainActor in self?.receive(connection) }
    }
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(600)) } catch { return }
      self?.fail(BBPlanFailure(.expiredAttempt))
    }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        ready = continuation
        created.start(queue: DispatchQueue(label: "ca.milan.blackbox.oauth.loopback"))
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.cancel() }
    }
  }
  func cancel() {
    listener?.cancel()
    listener = nil
    timeout?.cancel()
    timeout = nil
    for connection in connections.values { connection.cancel() }
    connections.removeAll()
    let continuation = ready
    ready = nil
    continuation?.resume(throwing: CancellationError())
    onCallback = nil
  }
  private func stateChanged(_ state: NWListener.State) {
    guard listener != nil else { return }
    switch state {
    case .ready:
      guard let bound = listener?.port else {
        fail(BBPlanFailure(.invalidCallback))
        return
      }
      port = bound.rawValue
      let continuation = ready
      ready = nil
      continuation?.resume(
        returning: URL(string: "http://127.0.0.1:\(bound.rawValue)/auth/callback")!)
    case .failed: fail(BBPlanFailure(.network))
    default: break
    }
  }
  private func fail(_ error: Error) {
    let callback = onCallback
    let continuation = ready
    ready = nil
    continuation?.resume(throwing: error)
    cancel()
    callback?(.failure(error))
  }
  private func receive(_ connection: NWConnection) {
    guard listener != nil, connections.count < 4 else {
      connection.cancel()
      return
    }
    connections[ObjectIdentifier(connection)] = connection
    connection.start(queue: DispatchQueue(label: "ca.milan.blackbox.oauth.callback"))
    read(connection, accumulated: Data())
  }
  private func read(_ connection: NWConnection, accumulated: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
      @Sendable [weak self] data, _, complete, error in
      Task { @MainActor in
        guard let self, self.listener != nil, self.connections[ObjectIdentifier(connection)] != nil
        else {
          connection.cancel()
          return
        }
        var bytes = accumulated
        if let data { bytes.append(data) }
        guard bytes.count <= 8192 else {
          self.respond(connection, status: 400)
          return
        }
        if bytes.range(of: Data("\r\n\r\n".utf8)) != nil {
          self.process(connection, bytes: bytes)
        } else if complete || error != nil {
          self.respond(connection, status: 400)
        } else {
          self.read(connection, accumulated: bytes)
        }
      }
    }
  }
  private func process(_ connection: NWConnection, bytes: Data) {
    guard let port, let request = String(data: bytes, encoding: .utf8) else {
      respond(connection, status: 400)
      return
    }
    let lines = request.components(separatedBy: "\r\n")
    let start = (lines.first ?? "").split(separator: " ")
    let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
    guard start.count == 3, start[0] == "GET", start[2] == "HTTP/1.1", hosts.count == 1,
      hosts[0].dropFirst(5).trimmingCharacters(in: .whitespaces) == "127.0.0.1:\(port)",
      start[1].hasPrefix("/auth/callback?"),
      let url = URL(string: "http://127.0.0.1:\(port)" + start[1]),
      url.path == "/auth/callback", let callback = onCallback
    else {
      respond(connection, status: 400)
      return
    }
    guard acceptsCallback?(url) == true else {respond(connection,status:400);return}
    // Browser text never reflects callback parameters, codes, credentials or identity.
    respond(connection, status: 200)
    onCallback = nil
    listener?.cancel()
    listener = nil
    timeout?.cancel()
    timeout = nil
    callback(.success(url))
  }
  private func respond(_ connection: NWConnection, status: Int) {
    let text =
      status == 200
      ? "Return to BlackBox to see the sign-in result."
      : "This request was not accepted. Return to BlackBox."
    let body = "<!doctype html><meta charset=utf-8><title>BlackBox sign-in</title><p>\(text)</p>"
    let message =
      "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Bad Request")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src 'none'\r\nConnection: close\r\n\r\n"
      + body
    connection.send(
      content: Data(message.utf8),
      completion: .contentProcessed { @Sendable [weak self] _ in
        connection.cancel()
        Task { @MainActor in self?.connections[ObjectIdentifier(connection)] = nil }
      })
  }
}
