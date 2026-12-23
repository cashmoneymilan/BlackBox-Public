import CryptoKit
import Darwin
import Foundation
import Security

public final class BBPlanKeychainVault: BBPlanVault, @unchecked Sendable {
  private let service = "ca.milan.blackbox.chatgpt.oauth"
  public init() {}
  public func hostID() throws -> String {
    var q = query
    q[kSecAttrAccount as String] = "host-identity"
    var read = q
    read[kSecReturnData as String] = true
    read[kSecMatchLimit as String] = kSecMatchLimitOne
    #if os(macOS)
    read[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
    #endif
    var item: CFTypeRef?
    let status = SecItemCopyMatching(read as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data,
      let value = String(data: data, encoding: .utf8), value.hasPrefix("urn:uuid:"),
      UUID(uuidString: String(value.dropFirst(9))) != nil { return value }
    guard status == errSecItemNotFound else { throw BBPlanFailure(.credentialStore) }
    let value = "urn:uuid:" + UUID().uuidString.lowercased()
    q[kSecValueData as String] = Data(value.utf8)
    #if os(iOS)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
    let added = SecItemAdd(q as CFDictionary, nil)
    if added == errSecDuplicateItem { return try hostID() }
    guard added == errSecSuccess else { throw BBPlanFailure(.credentialStore) }
    return value
  }
  public func load() throws -> BBPlanBook {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    #if os(macOS)
    q[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
    #endif
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    if status == errSecItemNotFound { return BBPlanBook() }
    guard status == errSecSuccess, let data = item as? Data,
      let book = try? JSONDecoder().decode(BBPlanBook.self, from: data)
    else { throw BBPlanFailure(.credentialStore) }
    return book
  }
  public func save(_ book: BBPlanBook) throws {
    let data = try JSONEncoder().encode(book)
    var attributes: [String: Any] = [kSecValueData as String: data]
    #if os(iOS)
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
    let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if result == errSecItemNotFound {
      var q = query
      for (key, value) in attributes { q[key] = value }
      guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
        throw BBPlanFailure(.credentialStore)
      }
    } else if result != errSecSuccess {
      throw BBPlanFailure(.credentialStore)
    }
  }
  // macOS uses the login keychain and its access controls. iOS retains its
  // device-only accessibility class; these credentials are never iCloud-synced.
  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: "registrations", kSecAttrSynchronizable as String: false,
    ]
  }
}

public struct BBPlanHTTP: Sendable {
  public let session: URLSession
  public init(session: URLSession? = nil) {
    let c = session?.configuration ?? URLSessionConfiguration.ephemeral
    c.httpCookieStorage = nil
    c.urlCredentialStorage = nil
    c.urlCache = nil
    c.httpShouldSetCookies = false
    c.timeoutIntervalForRequest = 45
    c.timeoutIntervalForResource = 120
    self.session = URLSession(configuration: c, delegate: BBPlanNoRedirect(), delegateQueue: nil)
  }
  public func data(_ request: URLRequest, limit: Int = 262_144) async throws -> (
    Data, HTTPURLResponse
  ) {
    do {
      try Task.checkCancellation()
      let (bytes, response) = try await session.bytes(for: request)
      guard let response = response as? HTTPURLResponse else {
        throw BBPlanFailure(.invalidResponse, code: "http_non_http_response")
      }
      func oversized(_ stage: String) -> BBPlanFailure {
        BBPlanFailure(
          .invalidResponse, status: response.statusCode, code: "http_response_too_large",
          requestID: Self.requestID(response), bodyShape: ["body.limit." + stage])
      }
      guard response.expectedContentLength <= limit else { throw oversized("declared") }
      var data = Data()
      for try await byte in bytes {
        try Task.checkCancellation()
        guard data.count < limit else { throw oversized("received") }
        data.append(byte)
      }
      return (data, response)
    } catch is CancellationError { throw CancellationError() } catch let error as URLError
      where error.code == .cancelled
    { throw CancellationError() } catch let error as BBPlanFailure { throw error } catch {
      throw BBPlanFailure(.network)
    }
  }
  public static func form(_ values: [String: String]) -> Data {
    var components = URLComponents()
    components.queryItems = values.sorted { $0.key < $1.key }.map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    // '+' is data in URLComponents but is a space in application/x-www-form-urlencoded.
    return Data(
      (components.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
  }
  public static func post(_ endpoint: String, values: [String: String]) -> URLRequest {
    var request = URLRequest(url: URL(string: endpoint)!)
    request.httpMethod = "POST"
    request.timeoutInterval = 45
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = form(values)
    return request
  }
  public static func requestID(_ response: HTTPURLResponse) -> String? {
    response.value(forHTTPHeaderField: "openai-request-id")
      ?? response.value(forHTTPHeaderField: "x-request-id")
  }
}

private final class BBPlanNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

/// A separate, owner-only lock serializes rotating credentials even across two app processes.
final class BBPlanCredentialLease: @unchecked Sendable {
  private let fd: Int32
  init(directory: URL) throws {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    fd = open(
      directory.appendingPathComponent("oauth.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw BBPlanFailure(.credentialStore) }
  }
  func acquire() async throws {
    for _ in 0..<300 {
      try Task.checkCancellation()
      if flock(fd, LOCK_EX | LOCK_NB) == 0 { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw BBPlanFailure(.temporary)
  }
  deinit {
    flock(fd, LOCK_UN)
    close(fd)
  }
}

public actor BBChatGPTAuth {
  public let http: BBPlanHTTP
  private let vault: any BBPlanVault
  private let lockDirectory: URL
  private let now: @Sendable () -> Date
  private var generation = 0
  private var pendingStates = Set<String>()
  private var blocked: [String: BBPlanFailure] = [:]
  private var refreshes: [String: Task<BBPlanCredentials, Error>] = [:]
  private var inferenceBusy = false
  public init(
    vault: any BBPlanVault = BBPlanKeychainVault(), session: URLSession? = nil,
    lockDirectory: URL, now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.vault = vault
    http = BBPlanHTTP(session: session)
    self.lockDirectory = lockDirectory
    self.now = now
  }
  public func snapshot() throws -> BBPlanSnapshot {
    let book = try vault.load()
    let all = book.registrations
    return .init(
      profiles: all.map(\.profile),
      connectedIDs: Set(all.filter { $0.accessToken != nil }.map { $0.profile.id }),
      enabledIDs: Set(all.filter { $0.planEnabled && $0.accessToken != nil }.map { $0.profile.id }),
      blocked: book.blocked.merging(blocked) { _, latest in latest })
  }
  public func withInference<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws
    -> T
  {
    while inferenceBusy {
      try Task.checkCancellation()
      try await Task.sleep(for: .milliseconds(30))
    }
    try Task.checkCancellation()
    inferenceBusy = true
    defer { inferenceBusy = false }
    return try await operation()
  }
  public func authorizationURL(_ attempt: BBOAuthAttempt, requestConsent: Bool = false) throws
    -> URL
  {
    guard now() < attempt.expiresAt, !pendingStates.contains(attempt.state) else {
      throw BBPlanFailure(.expiredAttempt)
    }
    pendingStates.insert(attempt.state)
    let saved = try vault.load().registrations.first { $0.profile.id == attempt.returning?.id }
    guard attempt.returning == nil || saved?.profile == attempt.returning else {
      throw BBPlanFailure(.disconnected)
    }
    return attempt.authorizationURL(idTokenHint: saved?.idToken, requestConsent: requestConsent)
  }
  public func cancelPendingChanges() {
    generation += 1
    pendingStates.removeAll()
  }
  public func finish(_ attempt: BBOAuthAttempt, callback: URL) async throws -> BBPlanProfile {
    guard pendingStates.remove(attempt.state) != nil else {
      throw BBPlanFailure(.invalidCallback)
    }
    let stamp = generation
    let values = try attempt.callbackValues(callback, now: now())
    let response = try await tokenResponse(
      BBPlanHTTP.post(
        "https://auth.openai.com/api/accounts/oauth/token",
        values: [
          "grant_type": "authorization_code", "client_id": values.clientID, "code": values.code,
          "code_verifier": attempt.verifier, "redirect_uri": attempt.callback.absoluteString,
          "resource": "https://api.openai.com/v1",
        ]))
    guard let idToken = response.idToken else { throw BBPlanFailure(.invalidIdentity) }
    let identity = try await verify(
      idToken, clientID: values.clientID, nonce: attempt.nonce,
      subject: attempt.returning?.subject)
    let id = SHA256.hash(
      data: Data(("https://auth.openai.com|" + values.clientID + "|" + identity.subject).utf8)
    )
    .map { String(format: "%02x", $0) }.joined()
    let profile = BBPlanProfile(
      id: id, clientID: values.clientID, subject: identity.subject,
      email: identity.email,
      label: (identity.email ?? "ChatGPT account") + " · " + String(id.prefix(6)))
    guard stamp == generation else { throw CancellationError() }
    let lease = try BBPlanCredentialLease(directory: lockDirectory)
    try await lease.acquire()
    defer { withExtendedLifetime(lease) {} }
    guard stamp == generation else { throw CancellationError() }
    var book = try vault.load()
    book.registrations.removeAll { $0.profile.id == id }
    book.registrations.append(try credentials(response, profile: profile, previous: nil))
    book.blocked[id] = nil
    try vault.save(book)
    blocked[id] = nil
    return profile
  }
  public func access(profileID: String) async throws -> String {
    if let failure = try blocked[profileID] ?? vault.load().blocked[profileID] { throw failure }
    let record = try read(profileID)
    guard record.planEnabled else { throw BBPlanFailure(.consent) }
    guard let token = record.accessToken else { throw BBPlanFailure(.disconnected) }
    if record.expiresAt.timeIntervalSince(now()) > 60 { return token }
    let refreshed = try await refresh(profileID)
    guard refreshed.planEnabled, let token = refreshed.accessToken else {
      throw BBPlanFailure(.consent)
    }
    return token
  }
  private func refresh(_ id: String) async throws -> BBPlanCredentials {
    if let active = refreshes[id] { return try await active.value }
    let task = Task { try await self.performRefresh(id) }
    refreshes[id] = task
    defer { refreshes[id] = nil }
    return try await task.value
  }
  private func performRefresh(_ id: String) async throws -> BBPlanCredentials {
    let lease = try BBPlanCredentialLease(directory: lockDirectory)
    try await lease.acquire()
    defer { withExtendedLifetime(lease) {} }
    let previous = try read(id)
    guard previous.accessToken != nil, let refresh = previous.refreshToken else {
      throw BBPlanFailure(.disconnected)
    }
    if previous.expiresAt.timeIntervalSince(now()) > 60 { return previous }
    if let earliest = previous.earliestRefreshAt, now() < earliest {
      throw BBPlanFailure(.temporary)
    }
    do {
      let reply = try await tokenResponse(
        BBPlanHTTP.post(
          "https://auth.openai.com/api/accounts/oauth/token",
          values: [
            "grant_type": "refresh_token", "client_id": previous.profile.clientID,
            "refresh_token": refresh, "resource": "https://api.openai.com/v1",
          ]))
      if let idToken = reply.idToken {
        _ = try await verify(
          idToken, clientID: previous.profile.clientID, nonce: nil,
          subject: previous.profile.subject)
      }
      try Task.checkCancellation()
      let next = try credentials(reply, profile: previous.profile, previous: previous)
      var book = try vault.load()
      guard let index = book.registrations.firstIndex(where: { $0.profile.id == id }),
        book.registrations[index].revision == previous.revision
      else { throw CancellationError() }
      book.registrations[index] = next
      try vault.save(book)
      if !next.planEnabled { blocked[id] = BBPlanFailure(.consent) }
      if let failure = blocked[id] {
        book.blocked[id] = failure
        try vault.save(book)
      }
      return next
    } catch let failure as BBPlanFailure {
      if Self.unusableRefresh(failure.code) {
        try clearTokens(id)
        blocked[id] = failure
        var book = try vault.load()
        book.blocked[id] = failure
        try vault.save(book)
      }
      throw failure
    }
  }
  public func models(profileID: String) async throws -> [BBPlanModel] {
    let token = try await access(profileID: profileID)
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    let (data, response) = try await http.data(request, limit: BBPlanCatalog.responseByteLimit)
    guard (200...299).contains(response.statusCode) else {
      let failure = BBPlanFailure.http(
        status: response.statusCode, data: data, requestID: BBPlanHTTP.requestID(response))
      try await noteFailure(failure, profileID: profileID)
      throw failure
    }
    return try BBPlanCatalog.decode(data, response: response)
  }
  public func noteFailure(_ failure: BBPlanFailure, profileID: String) async throws {
    let lease = try BBPlanCredentialLease(directory: lockDirectory)
    try await lease.acquire()
    defer { withExtendedLifetime(lease) {} }
    if [.usageLimit, .policy, .unsupported, .disconnected, .consent].contains(failure.kind) {
      blocked[profileID] = failure
      var book = try vault.load()
      book.blocked[profileID] = failure
      try vault.save(book)
    }
    // Only confirmed terminal codes clear credentials. Ambiguous 401s preserve them for diagnosis.
    if failure.code == "subscription_sharing_invalid_user" || Self.unusableRefresh(failure.code) {
      try clearTokens(profileID)
    }
  }
  public func resumeAfterReview(profileID: String) async throws {
    let lease = try BBPlanCredentialLease(directory: lockDirectory)
    try await lease.acquire()
    defer { withExtendedLifetime(lease) {} }
    var book = try vault.load()
    book.blocked[profileID] = nil
    try vault.save(book)
    blocked[profileID] = nil
  }
  /// Returns false when remote revocation could not be confirmed; local sign-out still completes.
  public func signOut(profileID: String) async throws -> Bool {
    generation += 1
    refreshes[profileID]?.cancel()
    blocked[profileID] = BBPlanFailure(.disconnected)
    let lease = try BBPlanCredentialLease(directory: lockDirectory)
    try await lease.acquire()
    defer { withExtendedLifetime(lease) {} }
    let record = try read(profileID)
    var confirmed = record.refreshToken == nil
    if let refresh = record.refreshToken {
      do {
        let (data, httpResponse) = try await http.data(
          URLRequest(url: URL(string: "https://auth.openai.com/.well-known/openid-configuration")!))
        let discovery = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard httpResponse.statusCode == 200,
          discovery?["issuer"] as? String == "https://auth.openai.com",
          discovery?["revocation_endpoint"] as? String
            == "https://auth.openai.com/api/accounts/oauth/revoke"
        else { throw BBPlanFailure(.invalidResponse) }
        for attempt in 0..<3 {
          do {
            let (_, result) = try await http.data(
              BBPlanHTTP.post(
                "https://auth.openai.com/api/accounts/oauth/revoke",
                values: [
                  "token": refresh, "token_type_hint": "refresh_token",
                  "client_id": record.profile.clientID,
                ]))
            if result.statusCode == 200 {
              confirmed = true
              break
            }
            if result.statusCode < 500 { break }
          } catch is CancellationError { throw CancellationError() } catch {}
          if attempt < 2 { try await Task.sleep(for: .milliseconds(200 * (attempt + 1))) }
        }
      } catch {}
    }
    try clearTokens(profileID)
    var book = try vault.load()
    book.blocked[profileID] = BBPlanFailure(.disconnected)
    try vault.save(book)
    return confirmed
  }
  private func read(_ id: String) throws -> BBPlanCredentials {
    guard let result = try vault.load().registrations.first(where: { $0.profile.id == id }) else {
      throw BBPlanFailure(.disconnected)
    }
    return result
  }
  private func clearTokens(_ id: String) throws {
    var book = try vault.load()
    guard let index = book.registrations.firstIndex(where: { $0.profile.id == id }) else { return }
    book.registrations[index].accessToken = nil
    book.registrations[index].refreshToken = nil
    book.registrations[index].idToken = nil
    book.registrations[index].scopes = []
    book.registrations[index].revision = UUID().uuidString
    try vault.save(book)
  }
  private struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let tokenType: String
    let expiresIn: Double
    let scope: String?
    let earliestRefreshAt: Double?
    enum CodingKeys: String, CodingKey {
      case accessToken = "access_token"
      case refreshToken = "refresh_token"
      case idToken = "id_token"
      case tokenType = "token_type"
      case expiresIn = "expires_in"
      case scope
      case earliestRefreshAt = "earliest_refresh_at"
    }
  }
  private func tokenResponse(_ request: URLRequest) async throws -> TokenResponse {
    let (data, response) = try await http.data(request)
    guard response.statusCode == 200 else {
      // OAuth errors use a string error field, rather than a Responses error object.
      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
      throw BBPlanFailure.classified(
        status: response.statusCode, code: object["error"] as? String,
        requestID: BBPlanHTTP.requestID(response), bodyShape: Array(object.keys))
    }
    guard let value = try? JSONDecoder().decode(TokenResponse.self, from: data),
      value.tokenType.lowercased() == "bearer",
      !value.accessToken.isEmpty, value.accessToken.utf8.count <= 131_072,
      !value.accessToken.contains(where: { $0.isNewline }), value.expiresIn.isFinite,
      (1...86_400).contains(value.expiresIn)
    else { throw BBPlanFailure(.invalidResponse) }
    return value
  }
  private func credentials(
    _ reply: TokenResponse, profile: BBPlanProfile, previous: BBPlanCredentials?
  ) throws -> BBPlanCredentials {
    guard let scope = reply.scope ?? previous?.scopes.joined(separator: " ") else {
      throw BBPlanFailure(.consent)
    }
    let scopes = scope.split(separator: " ").map(String.init)
    guard scopes.count <= 32, scopes.allSatisfy({ BBPlanFailure.identifier($0) != nil }),
      previous != nil || scopes.contains("openid"),
      !scopes.contains("offline_access")
        || (reply.refreshToken.map {
          !$0.isEmpty && $0.utf8.count <= 131_072 && !$0.contains(where: { $0.isNewline })
        } == true)
    else { throw BBPlanFailure(.invalidResponse) }
    return .init(
      profile: profile, accessToken: reply.accessToken,
      refreshToken: reply.refreshToken ?? previous?.refreshToken,
      idToken: reply.idToken ?? previous?.idToken, scopes: scopes,
      expiresAt: now().addingTimeInterval(reply.expiresIn),
      earliestRefreshAt: reply.earliestRefreshAt.map(Date.init(timeIntervalSince1970:)),
      revision: UUID().uuidString)
  }
  private func verify(_ token: String, clientID: String, nonce: String?, subject: String?)
    async throws -> BBVerifiedIdentity
  {
    let (configuration, response) = try await http.data(
      URLRequest(url: URL(string: "https://auth.openai.com/.well-known/openid-configuration")!))
    let discovery = try JSONSerialization.jsonObject(with: configuration) as? [String: Any]
    guard response.statusCode == 200, discovery?["issuer"] as? String == "https://auth.openai.com",
      discovery?["jwks_uri"] as? String == "https://auth.openai.com/.well-known/jwks.json"
    else { throw BBPlanFailure(.invalidIdentity) }
    let (keys, keyResponse) = try await http.data(
      URLRequest(url: URL(string: "https://auth.openai.com/.well-known/jwks.json")!))
    guard keyResponse.statusCode == 200 else { throw BBPlanFailure(.invalidIdentity) }
    do {
      return try BBOpenAIIdentity.verify(
        token: token, jwks: keys, clientID: clientID, nonce: nonce, expectedSubject: subject,
        now: now())
    } catch { throw BBPlanFailure(.invalidIdentity) }
  }
  private static func unusableRefresh(_ code: String?) -> Bool {
    [
      "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
      "refresh_token_invalidated", "refresh_token_reused",
    ].contains(code ?? "")
  }
}
