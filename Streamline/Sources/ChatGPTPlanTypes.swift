import Foundation

public struct BBPlanFailure: Error, LocalizedError, Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case disconnected, consent, usageLimit, policy, unsupported, temporary, network
    case invalidIdentity, invalidCallback, expiredAttempt, invalidResponse, incomplete,
      credentialStore
  }
  public let kind: Kind
  public var status: Int?
  public var code: String?
  public var parameter: String?
  public var requestID: String?
  public var bodyShape: [String]
  public init(
    _ kind: Kind, status: Int? = nil, code: String? = nil, parameter: String? = nil,
    requestID: String? = nil, bodyShape: [String] = []
  ) {
    self.kind = kind
    self.status = status
    self.code = Self.identifier(code)
    self.parameter = Self.identifier(parameter)
    self.requestID = Self.identifier(requestID)
    self.bodyShape = bodyShape.compactMap(Self.identifier).sorted()
  }
  public var retryable: Bool { kind == .temporary || kind == .network }
  public var errorDescription: String? {
    switch kind {
    case .disconnected: "ChatGPT is disconnected. Continue with ChatGPT to reconnect."
    case .consent: "ChatGPT plan access or selected-text permission is disabled."
    case .usageLimit:
      "ChatGPT plan requests are paused. Review your plan or app limit in Manage usage."
    case .policy:
      "ChatGPT plan access was restricted. Review the selected account and app permissions."
    case .unsupported:
      "This model or request capability is unavailable for your ChatGPT connection."
    case .temporary: "ChatGPT is temporarily unavailable. Your connection has been preserved."
    case .network: "ChatGPT could not be reached. Your connection has been preserved."
    case .invalidIdentity:
      "The ChatGPT sign-in identity could not be verified. Start a fresh sign-in."
    case .invalidCallback: "The ChatGPT callback could not be verified. Start a fresh sign-in."
    case .expiredAttempt: "The ChatGPT sign-in attempt expired. Start a fresh sign-in."
    case .invalidResponse:
      "ChatGPT returned an unsupported response. No partial answer was displayed."
    case .incomplete: "The ChatGPT stream did not complete. No partial answer was displayed."
    case .credentialStore: "BlackBox’s protected ChatGPT credential storage is unavailable."
    }
  }
  public var diagnostic: String {
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys]
    return (try? e.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? kind.rawValue
  }
  public static func identifier(_ value: String?) -> String? {
    guard let value, !value.isEmpty, value.utf8.count <= 160,
      value.unicodeScalars.allSatisfy({
        CharacterSet(
          charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.[]/"
        ).contains($0)
      })
    else { return nil }
    return value
  }
  public static func http(status: Int, data: Data, requestID: String?) -> Self {
    let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    let error = obj["error"] as? [String: Any] ?? [:]
    return classified(
      status: status, code: error["code"] as? String,
      parameter: error["param"] as? String, requestID: requestID,
      bodyShape: Array(obj.keys) + error.keys.map { "error." + $0 })
  }
  public static func classified(
    status: Int?, code: String?, parameter: String? = nil,
    requestID: String? = nil, bodyShape: [String] = []
  ) -> Self {
    let kind: Kind
    switch code {
    case "subscription_sharing_usage_limit_exceeded": kind = .usageLimit
    case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
      kind = .temporary
    case "subscription_sharing_unsupported_capability": kind = .unsupported
    case "subscription_sharing_user_not_eligible", "subscription_sharing_route_not_supported",
      "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context":
      kind = .policy
    case "subscription_sharing_invalid_user", "invalid_grant", "invalid_refresh_token",
      "token_expired", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused":
      kind = .disconnected
    default:
      switch status ?? 0 {
      case 401: kind = .disconnected
      case 403: kind = .policy
      case 429: kind = .usageLimit
      case 500...599: kind = .temporary
      default: kind = .invalidResponse
      }
    }
    return .init(
      kind, status: status, code: code, parameter: parameter,
      requestID: requestID, bodyShape: bodyShape)
  }
}

public struct BBPlanModel: Codable, Equatable, Identifiable, Sendable {
  public let slug: String
  public let displayName: String
  public let visibility: String
  public var id: String { slug }
  enum CodingKeys: String, CodingKey {
    case slug
    case displayName = "display_name"
    case visibility
  }
}

public struct BBPlanProfile: Codable, Equatable, Identifiable, Sendable {
  public let id: String
  public let clientID: String
  public let subject: String
  public let email: String?
  public let label: String
}

public struct BBPlanCredentials: Codable, Sendable, CustomStringConvertible,
  CustomDebugStringConvertible
{
  public let profile: BBPlanProfile
  public var accessToken: String?
  public var refreshToken: String?
  public var idToken: String?
  public var scopes: [String]
  public var expiresAt: Date
  public var earliestRefreshAt: Date?
  public var revision: String
  public var planEnabled: Bool {
    scopes.contains("chatgpt.tokens.use.direct") && scopes.contains("resource.invoke")
  }
  public var description: String { "BBPlanCredentials(<redacted>)" }
  public var debugDescription: String { description }
}

public struct BBPlanBook: Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible
{
  public var registrations: [BBPlanCredentials] = []
  public var blocked: [String: BBPlanFailure] = [:]
  public var description: String { "BBPlanBook(<redacted>)" }
  public var debugDescription: String { description }
  public init() {}
}
public protocol BBPlanVault: Sendable {
  func load() throws -> BBPlanBook
  func save(_ book: BBPlanBook) throws
}

public struct BBPlanSnapshot: Sendable {
  public let profiles: [BBPlanProfile]
  public let connectedIDs: Set<String>
  public let enabledIDs: Set<String>
  public let blocked: [String: BBPlanFailure]
}
