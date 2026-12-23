import CryptoKit
import Foundation
import Security

public struct BBOAuthAttempt: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
  public let state: String
  public let nonce: String
  public let verifier: String
  public let callback: URL
  public let hostID: String
  public let returning: BBPlanProfile?
  public let expiresAt: Date
  public init(
    callback: URL, hostID: String, returning: BBPlanProfile? = nil,
    now: Date = Date()
  ) throws {
    guard callback.scheme == "http", callback.host == "127.0.0.1",
      callback.port.map({ (1...65535).contains($0) }) == true,
      callback.path == "/auth/callback", callback.query == nil, callback.fragment == nil,
      callback.user == nil, callback.password == nil, hostID.hasPrefix("urn:uuid:"),
      UUID(uuidString: String(hostID.dropFirst(9))) != nil
    else { throw BBPlanFailure(.invalidCallback) }
    state = try Self.random()
    nonce = try Self.random()
    verifier = try Self.random(bytes: 64)
    self.callback = callback
    self.hostID = hostID
    self.returning = returning
    expiresAt = now.addingTimeInterval(600)
  }
  public var description: String { "BBOAuthAttempt(<redacted>)" }
  public var debugDescription: String { description }
  public func authorizationURL(idTokenHint: String? = nil, requestConsent: Bool = false) -> URL {
    var p = URLComponents(string: "https://auth.openai.com/api/accounts/authorize")!
    var q: [String: String] = [
      "client_id": returning?.clientID ?? "dynamic_agent_client", "ext_agent_host_id": hostID,
      "response_type": "code", "redirect_uri": callback.absoluteString,
      "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
      "resource": "https://api.openai.com/v1", "state": state, "nonce": nonce,
      "code_challenge_method": "S256",
      "code_challenge": Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8)))),
    ]
    if returning == nil { q["agent_name_hint"] = "BlackBox" }
    if let idTokenHint { q["id_token_hint"] = idTokenHint }
    if let email = returning?.email { q["login_hint"] = email }
    if requestConsent { q["prompt"] = "consent" }
    p.queryItems = q.sorted(by: { $0.key < $1.key }).map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    return p.url!
  }
  public func callbackValues(_ url: URL, now: Date = Date()) throws -> (
    code: String, clientID: String
  ) {
    guard now < expiresAt else { throw BBPlanFailure(.expiredAttempt) }
    guard url.scheme == callback.scheme, url.host == callback.host, url.port == callback.port,
      url.path == callback.path, url.user == nil, url.password == nil, url.fragment == nil,
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { throw BBPlanFailure(.invalidCallback) }
    var values: [String: String] = [:]
    for item in parts.queryItems ?? [] {
      guard values[item.name] == nil, let value = item.value, value.utf8.count <= 4096 else {
        throw BBPlanFailure(.invalidCallback)
      }
      values[item.name] = value
    }
    guard Self.equal(values["state"] ?? "", state) else { throw BBPlanFailure(.invalidCallback) }
    if values["error"] != nil {
      throw BBPlanFailure(values["error"] == "access_denied" ? .consent : .invalidCallback)
    }
    guard let code = values["code"], !code.isEmpty else { throw BBPlanFailure(.invalidCallback) }
    let clientID = values["client_id"] ?? returning?.clientID
    guard let clientID, clientID != "dynamic_agent_client", clientID.utf8.count <= 200,
      BBPlanFailure.identifier(clientID) != nil,
      returning == nil || clientID == returning?.clientID
    else { throw BBPlanFailure(.invalidCallback) }
    return (code, clientID)
  }
  static func random(bytes: Int = 32) throws -> String {
    var data = Data(count: bytes)
    let result = data.withUnsafeMutableBytes { ptr in
      SecRandomCopyBytes(kSecRandomDefault, bytes, ptr.baseAddress!)
    }
    guard result == errSecSuccess else { throw BBPlanFailure(.invalidIdentity) }
    return base64url(data)
  }
  static func base64url(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  static func decodeBase64url(_ string: String) -> Data? {
    guard string.utf8.count <= 131_072,
      string.unicodeScalars.allSatisfy({
        CharacterSet(
          charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
        ).contains($0)
      })
    else { return nil }
    var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    s += String(repeating: "=", count: (4 - s.count % 4) % 4)
    return Data(base64Encoded: s)
  }
  static func equal(_ a: String, _ b: String) -> Bool {
    let left = Array(a.utf8)
    let right = Array(b.utf8)
    guard left.count == right.count else { return false }
    return zip(left, right).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
}

public struct BBVerifiedIdentity: Sendable {
  public let subject: String
  public let email: String?
}

public enum BBOpenAIIdentity {
  /// Uses Apple's maintained RSA verifier. Only the discovery-advertised RS256 is accepted.
  public static func verify(
    token: String, jwks: Data, clientID: String, nonce: String?,
    expectedSubject: String? = nil, now: Date = Date()
  ) throws -> BBVerifiedIdentity {
    let failure = BBPlanFailure(.invalidIdentity)
    let pieces = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard pieces.count == 3, token.utf8.count <= 131_072,
      let headerData = BBOAuthAttempt.decodeBase64url(pieces[0]),
      let claimsData = BBOAuthAttempt.decodeBase64url(pieces[1]),
      let signature = BBOAuthAttempt.decodeBase64url(pieces[2]),
      let header = try JSONSerialization.jsonObject(with: headerData) as? [String: Any],
      header["alg"] as? String == "RS256", header["crit"] == nil,
      let kid = header["kid"] as? String, !kid.isEmpty,
      let set = try JSONSerialization.jsonObject(with: jwks) as? [String: Any],
      let keys = set["keys"] as? [[String: Any]], keys.count <= 64
    else { throw failure }
    let matching = keys.filter { $0["kid"] as? String == kid }
    guard matching.count == 1, let jwk = matching.first, jwk["kty"] as? String == "RSA",
      jwk["alg"] == nil || jwk["alg"] as? String == "RS256",
      jwk["use"] == nil || jwk["use"] as? String == "sig",
      jwk["key_ops"] == nil || (jwk["key_ops"] as? [String])?.contains("verify") == true,
      let nString = jwk["n"] as? String, let eString = jwk["e"] as? String,
      let n = BBOAuthAttempt.decodeBase64url(nString), (256...1024).contains(n.count),
      let e = BBOAuthAttempt.decodeBase64url(eString), (1...8).contains(e.count),
      let key = SecKeyCreateWithData(
        sequence(integer(n) + integer(e)) as CFData,
        [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
          as CFDictionary, nil),
      SecKeyVerifySignature(
        key, .rsaSignatureMessagePKCS1v15SHA256,
        Data((pieces[0] + "." + pieces[1]).utf8) as CFData, signature as CFData, nil),
      let claims = try JSONSerialization.jsonObject(with: claimsData) as? [String: Any],
      claims["iss"] as? String == "https://auth.openai.com",
      let subject = claims["sub"] as? String, !subject.isEmpty, subject.utf8.count <= 1024,
      let exp = claims["exp"] as? Double, exp.isFinite, exp > now.timeIntervalSince1970 - 5,
      let iat = claims["iat"] as? Double, iat.isFinite, iat <= now.timeIntervalSince1970 + 5,
      expectedSubject == nil || subject == expectedSubject
    else { throw failure }
    let audiences = (claims["aud"] as? [String]) ?? (claims["aud"] as? String).map { [$0] } ?? []
    guard audiences.contains(clientID),
      audiences.count <= 1 || claims["azp"] as? String == clientID,
      claims["nbf"] == nil
        || (claims["nbf"] as? Double).map({ $0 <= now.timeIntervalSince1970 + 5 }) == true,
      nonce == nil || BBOAuthAttempt.equal(claims["nonce"] as? String ?? "", nonce!)
    else { throw failure }
    let email = (claims["email"] as? String).flatMap { value -> String? in
      value.utf8.count <= 254 && !value.contains(where: { $0.isNewline }) ? value : nil
    }
    return BBVerifiedIdentity(subject: subject, email: email)
  }
  private static func length(_ count: Int) -> Data {
    if count < 128 { return Data([UInt8(count)]) }
    var count = count
    var bytes: [UInt8] = []
    while count > 0 {
      bytes.insert(UInt8(count & 255), at: 0)
      count >>= 8
    }
    return Data([0x80 | UInt8(bytes.count)] + bytes)
  }
  private static func integer(_ bytes: Data) -> Data {
    var value = bytes
    while value.count > 1 && value.first == 0 { value.removeFirst() }
    if (value.first ?? 0) & 0x80 != 0 { value.insert(0, at: 0) }
    return Data([0x02]) + length(value.count) + value
  }
  private static func sequence(_ bytes: Data) -> Data { Data([0x30]) + length(bytes.count) + bytes }
}
