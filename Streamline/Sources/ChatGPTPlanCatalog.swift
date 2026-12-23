import Foundation

/// Decode only displayable catalog entries; diagnostics contain fixed shape labels, never field values.
enum BBPlanCatalog {
  // Catalog entries include provider metadata beyond the three picker fields.
  static let responseByteLimit = 2 * 1024 * 1024
  static func decode(_ data: Data, response: HTTPURLResponse) throws -> [BBPlanModel] {
    func failure(_ code: String, _ shape: [String] = []) -> BBPlanFailure {
      BBPlanFailure(
        .invalidResponse, status: response.statusCode, code: code,
        requestID: BBPlanHTTP.requestID(response), bodyShape: shape)
    }
    let json: Any
    do { json = try JSONSerialization.jsonObject(with: data) } catch {
      throw failure("catalog_invalid_json", ["body.non_json"])
    }
    guard let object = json as? [String: Any] else {
      throw failure("catalog_invalid_root", ["root." + kind(json)])
    }
    let shape = ["root.object", "models." + kind(object["models"])]
    guard let entries = object["models"] as? [Any] else {
      throw failure("catalog_missing_models_array", shape)
    }
    guard entries.count <= 512 else { throw failure("catalog_too_many_models", shape) }
    var models: [BBPlanModel] = []
    var slugs = Set<String>()
    for value in entries {
      guard let item = value as? [String: Any] else {
        throw failure("catalog_invalid_entry", shape + ["entry." + kind(value)])
      }
      // The documented selector filters visibility before reading slug/display_name.
      // Hidden entries need not provide the fields required by a visible picker row.
      guard item["visibility"] as? String == "list" else { continue }
      let fields =
        shape + [
          "entry.visibility.string", "entry.slug." + kind(item["slug"]),
          "entry.display_name." + kind(item["display_name"]),
        ]
      guard let slug = item["slug"] as? String, BBPlanFailure.identifier(slug) != nil,
        let name = item["display_name"] as? String,
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        name.utf8.count <= 200
      else { throw failure("catalog_invalid_visible_model", fields) }
      guard slugs.insert(slug).inserted else {
        throw failure("catalog_duplicate_visible_model", fields)
      }
      models.append(BBPlanModel(slug: slug, displayName: name, visibility: "list"))
    }
    return models
  }
  private static func kind(_ value: Any?) -> String {
    guard let value else { return "missing" }
    if value is NSNull { return "null" }
    if value is String { return "string" }
    if value is [Any] { return "array" }
    if value is [String: Any] { return "object" }
    if value is NSNumber { return "scalar" }
    return "other"
  }
}
