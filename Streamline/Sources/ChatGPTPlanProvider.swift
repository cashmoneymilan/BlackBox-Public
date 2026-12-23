import Foundation

public struct BBPlanCompletion: Sendable {
  public let text: String
  public let inputTokens: Int?
  public let outputTokens: Int?
}

/// Partial text remains private to this bounded parser until response.completed.
public struct BBPlanSSE: Sendable {
  private var line = Data()
  private var dataLines: [String] = []
  private var eventName: String?
  private var received = 0
  private var deltas = ""
  private var terminal: BBPlanCompletion?
  public init() {}
  public mutating func append(_ byte: UInt8) throws {
    received += 1
    guard received <= 262_144 else {
      throw BBPlanFailure(.invalidResponse, code: "sse_total_limit")
    }
    guard line.count < 65_536 else {
      throw BBPlanFailure(.invalidResponse, code: "sse_line_limit")
    }
    if byte == 10 { try consumeLine() } else { line.append(byte) }
  }
  public mutating func finish() throws -> BBPlanCompletion {
    if !line.isEmpty { try consumeLine() }
    if !dataLines.isEmpty { try event() }
    guard let terminal else { throw BBPlanFailure(.incomplete) }
    return terminal
  }
  private mutating func consumeLine() throws {
    if line.last == 13 { line.removeLast() }
    guard let value = String(data: line, encoding: .utf8) else {
      throw BBPlanFailure(.invalidResponse, code: "sse_invalid_utf8")
    }
    line.removeAll(keepingCapacity: true)
    if value.isEmpty {
      try event()
      return
    }
    if value.hasPrefix(":") { return }
    if value.hasPrefix("event:") {
      eventName = String(value.dropFirst(6)).trimmingCharacters(in: .whitespaces)
    } else if value.hasPrefix("data:") {
      var text = String(value.dropFirst(5))
      if text.first == " " { text.removeFirst() }
      dataLines.append(text)
    }
  }
  private mutating func event() throws {
    defer {
      dataLines.removeAll(keepingCapacity: true)
      eventName = nil
    }
    guard !dataLines.isEmpty else { return }
    let raw = dataLines.joined(separator: "\n")
    if raw == "[DONE]" { return }
    guard let object = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
      let type = object["type"] as? String, eventName == nil || eventName == type,
      terminal == nil
    else { throw BBPlanFailure(.invalidResponse, code: "sse_event_shape") }
    switch type {
    case "response.output_text.delta":
      guard let text = object["delta"] as? String, deltas.utf8.count + text.utf8.count <= 65_536
      else {
        throw BBPlanFailure(.invalidResponse, code: "sse_delta_shape_or_limit")
      }
      deltas += text
    case "response.output_item.added":
      if let item = object["item"] as? [String: Any], let kind = item["type"] as? String,
        !["message", "reasoning"].contains(kind)
      {
        throw BBPlanFailure(.unsupported)
      }
    case "response.failed", "error":
      let response = object["response"] as? [String: Any] ?? object
      let error = response["error"] as? [String: Any] ?? response
      throw BBPlanFailure.classified(
        status: nil, code: error["code"] as? String,
        parameter: error["param"] as? String, bodyShape: Array(object.keys))
    case "response.incomplete": throw BBPlanFailure(.incomplete)
    case "response.completed":
      guard let response = object["response"] as? [String: Any],
        response["status"] as? String == "completed",
        let output = response["output"] as? [[String: Any]], output.count <= 128
      else { throw BBPlanFailure(.invalidResponse, code: "sse_completed_shape") }
      var text = ""
      for item in output {
        if item["type"] as? String == "reasoning" { continue }
        guard item["type"] as? String == "message",
          item["role"] as? String == "assistant",
          let content = item["content"] as? [[String: Any]], content.count <= 64
        else { throw BBPlanFailure(.unsupported, code: "sse_output_item_shape") }
        for part in content {
          guard part["type"] as? String == "output_text", let value = part["text"] as? String,
            text.utf8.count + value.utf8.count <= 65_536
          else { throw BBPlanFailure(.invalidResponse, code: "sse_output_text_shape_or_limit") }
          text += value
        }
      }
      // A completed response is authoritative. Some plan streams omit the
      // duplicate terminal text; accumulated deltas become eligible only here,
      // after completed status and all terminal item/tool checks have passed.
      let completedText = text.isEmpty ? deltas : text
      guard !completedText.isEmpty else {
        throw BBPlanFailure(.invalidResponse, code: "sse_empty_completed_text")
      }
      let usage = response["usage"] as? [String: Any] ?? [:]
      func count(_ name: String) -> Int? {
        guard let n = usage[name] as? Int, (0...100_000_000).contains(n) else { return nil }
        return n
      }
      terminal = .init(
        text: completedText, inputTokens: count("input_tokens"),
        outputTokens: count("output_tokens"))
    default: break
    }
  }
}

enum BBPlanWireShape {
  static func contentType(_ value: String?) -> String {
    let type =
      value?.lowercased().split(separator: ";", maxSplits: 1).first.map(String.init)?
      .trimmingCharacters(in: .whitespaces) ?? ""
    switch type {
    case "text/event-stream": return "sse"
    case "application/json": return "json"
    case "text/html": return "html"
    case "text/plain": return "text"
    case "application/octet-stream": return "binary"
    case "": return "missing"
    default: return "other"
    }
  }
  static func body(_ data: Data) -> [String] {
    if let prefix = String(data: data.prefix(256), encoding: .utf8)?.trimmingCharacters(
      in: .whitespacesAndNewlines), prefix.hasPrefix("event:") || prefix.hasPrefix("data:")
    {
      return ["body.sse_prefix"]
    }
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return ["body.non_json_object"]
    }
    let fields = ["type", "object", "status", "output", "usage", "error", "models", "data"]
    var shape = ["body.json_object"]
    for field in fields where object[field] != nil {
      let value = object[field]!
      let type =
        value is NSNull
        ? "null"
        : value is String
          ? "string" : value is [Any] ? "array" : value is [String: Any] ? "object" : "scalar"
      shape.append("body." + field + "." + type)
    }
    if object["object"] as? String == "response" { shape.append("body.response_object") }
    if object["type"] as? String == "response.completed" { shape.append("body.completion_event") }
    if object["status"] as? String == "completed" { shape.append("body.status_completed") }
    return shape
  }
}

public struct BBChatGPTProvider: Sendable {
  public let auth: BBChatGPTAuth
  public let profileID: String
  public let model: String
  public let availableModels: [BBPlanModel]
  public let selectedTextConsent: Bool
  public let metrics=BBTransportMetrics()
  public init(
    auth: BBChatGPTAuth, profileID: String, model: String,
    availableModels: [BBPlanModel], selectedTextConsent: Bool
  ) {
    self.auth = auth
    self.profileID = profileID
    self.model = model
    self.availableModels = availableModels
    self.selectedTextConsent = selectedTextConsent
  }
  public func complete(_ request: BBPlanRequest) async throws -> String {
    guard selectedTextConsent else { throw BBPlanFailure(.consent) }
    return try await auth.withInference { try await perform(request) }
  }
  private func perform(_ request: BBPlanRequest) async throws -> String {
    guard availableModels.contains(where: { $0.slug == model }),
      request.estimatedInputTokens <= request.maxInputTokens,
      (1...4096).contains(request.maxOutputTokens)
    else { throw BBPlanFailure(.unsupported) }
    let payload = try JSONEncoder().encode(request)
    guard payload.count <= 131_072 else { throw BBPlanFailure(.unsupported) }
    let token = try await auth.access(profileID: profileID)
    struct Input: Encodable {
      let role: String
      let content: String
    }
    struct Body: Encodable {
      let model: String
      let instructions: String
      let input: [Input]
      let store: Bool
      let stream: Bool
    }
    var wire = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    wire.httpMethod = "POST"
    wire.timeoutInterval = 45
    wire.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    wire.setValue("application/json", forHTTPHeaderField: "Content-Type")
    wire.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    wire.httpBody = try JSONEncoder().encode(
      Body(
        model: model,
        instructions: request.trustedInstructions
          + " Keep the complete JSON concise; aim below \(request.maxOutputTokens) output tokens.",
        input: [.init(role: "user", content: String(decoding: payload, as: UTF8.self))],
        store: false, stream: true))
    guard (wire.httpBody?.count ?? Int.max) <= 131_072 else { throw BBPlanFailure(.unsupported) }
    let began = ContinuousClock.now
    var responseStatus: Int?
    var responseRequestID: String?
    do {
      try Task.checkCancellation()
      let (bytes, response) = try await auth.http.session.bytes(for: wire)
      guard let http = response as? HTTPURLResponse else {
        throw BBPlanFailure(.invalidResponse, code: "plan_non_http_response")
      }
      responseStatus = http.statusCode
      responseRequestID = BBPlanHTTP.requestID(http)
      guard response.expectedContentLength <= 262_144 else {
        throw BBPlanFailure(.invalidResponse, code: "plan_declared_response_limit")
      }
      if !(200...299).contains(http.statusCode) {
        var body = Data()
        for try await byte in bytes {
          try Task.checkCancellation()
          guard body.count < 262_144 else { throw BBPlanFailure(.invalidResponse) }
          body.append(byte)
        }
        throw BBPlanFailure.http(
          status: http.statusCode, data: body, requestID: BBPlanHTTP.requestID(http))
      }
      let contentType = BBPlanWireShape.contentType(
        http.value(forHTTPHeaderField: "Content-Type"))
      // The live plan route can omit this header. Its body must still pass the same
      // bounded SSE parser and response.completed validation; plain JSON stays rejected.
      guard contentType == "sse" || contentType == "missing" else {
        var body = Data()
        for try await byte in bytes {
          try Task.checkCancellation()
          guard body.count < 262_144 else {
            throw BBPlanFailure(.invalidResponse, code: "plan_unexpected_body_limit")
          }
          body.append(byte)
        }
        throw BBPlanFailure(
          .invalidResponse, code: "plan_content_type_not_sse",
          bodyShape: [
            "content_type."
              + BBPlanWireShape.contentType(http.value(forHTTPHeaderField: "Content-Type"))
          ] + BBPlanWireShape.body(body))
      }
      var parser = BBPlanSSE()
      for try await byte in bytes {
        try Task.checkCancellation()
        guard began.duration(to: ContinuousClock.now) < .seconds(120) else {
          throw BBPlanFailure(.incomplete)
        }
        do { try parser.append(byte) } catch var failure as BBPlanFailure {
          failure.requestID = BBPlanFailure.identifier(BBPlanHTTP.requestID(http))
          throw failure
        }
      }
      let result = try parser.finish()
      try Task.checkCancellation()
      let elapsed = began.duration(to:ContinuousClock.now).components
      await metrics.record(.init(inputTokens:result.inputTokens,outputTokens:result.outputTokens,elapsedSeconds:Double(elapsed.seconds)+Double(elapsed.attoseconds)/1e18))
      return result.text
    } catch is CancellationError { throw CancellationError() } catch let error as URLError
      where error.code == .cancelled
    { throw CancellationError() } catch var failure as BBPlanFailure {
      try Task.checkCancellation()
      if failure.status == nil { failure.status = responseStatus }
      if failure.requestID == nil {
        failure.requestID = BBPlanFailure.identifier(responseRequestID)
      }
      try await auth.noteFailure(failure, profileID: profileID)
      throw failure
    } catch { throw BBPlanFailure(.network) }
  }
}

public struct BBPlanRequest: Codable, Sendable {
  public let trustedInstructions:String
  public let input:String
  public var maxInputTokens:Int {16_384}
  public var maxOutputTokens:Int {1800}
  public var estimatedInputTokens:Int {(input.utf8.count+trustedInstructions.utf8.count)/3}
  public init(trustedInstructions:String,input:String) {self.trustedInstructions=trustedInstructions;self.input=input}
}

public struct BBTransportUsage:Sendable {public let inputTokens:Int?;public let outputTokens:Int?;public let elapsedSeconds:Double}
public actor BBTransportMetrics {public private(set) var latest:BBTransportUsage?;public init() {};public func record(_ value:BBTransportUsage) {latest=value}}
