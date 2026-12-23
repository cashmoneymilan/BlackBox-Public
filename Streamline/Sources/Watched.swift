import Foundation
import zlib

// Stremio's published watched-field wire format: anchor ID, position, zlib/base64 bitmap.
// Merge against the episode list; leave unrecognized fields untouched.
enum WatchedCodec {
    static func lastWatched(_ value: String?) -> String? {
        guard let value else { return nil }
        var parts = value.split(separator:":").map(String.init)
        guard parts.count >= 3, let data = Data(base64Encoded:parts.removeLast()), !data.isEmpty, data.count < 6000,
              let length = Int(parts.removeLast()), length > 0, length <= 32768, let bytes = decompress(data), (length-1)/8 < bytes.count,
              bytes[(length-1)/8] & (1 << ((length-1)%8)) != 0 else { return nil }
        return parts.joined(separator:":")
    }
    static func completing(_ videoID: String, item: MediaItem, previous: String?) -> String? {
        let episodes = (item.videos ?? []).sorted {
            if ($0.season ?? Int.min) != ($1.season ?? Int.min) { return ($0.season ?? Int.min) < ($1.season ?? Int.min) }
            if ($0.episode ?? Int.min) != ($1.episode ?? Int.min) { return ($0.episode ?? Int.min) < ($1.episode ?? Int.min) }
            return (CloudPolicy.date($0.released) ?? .distantPast) < (CloudPolicy.date($1.released) ?? .distantPast)
        }
        let ids = episodes.map(\.id)
        guard ids.count <= 32768, let position = ids.firstIndex(of:videoID) else { return nil }
        var bytes = [UInt8](repeating:0,count:(ids.count+7)/8)
        if let previous {
            var parts = previous.split(separator:":").map(String.init)
            guard parts.count >= 3, let compressed = Data(base64Encoded:parts.removeLast()), let anchorLength = Int(parts.removeLast()), anchorLength > 0, anchorLength <= 32768, !compressed.isEmpty, compressed.count < 6000,
                  let anchor = ids.firstIndex(of:parts.joined(separator:":")), let old = decompress(compressed) else { return nil }
            let offset = anchorLength - anchor - 1
            if offset == 0 { bytes = old + Array(repeating:0,count:max(0,bytes.count-old.count)) }
            else {
                for index in ids.indices {
                    let oldPosition = index+offset
                    if oldPosition >= 0 && oldPosition < ids.count && oldPosition/8 < old.count && old[oldPosition/8] & (1 << (oldPosition%8)) != 0 { bytes[index/8] |= 1 << (index%8) }
                }
            }
        }
        bytes[position/8] |= 1 << (position%8)
        guard let last = ids.indices.last(where:{bytes[$0/8] & (1 << ($0%8)) != 0}), let packed = compress(bytes) else { return nil }
        return "\(ids[last]):\(last+1):\(packed.base64EncodedString())"
    }
    private static func decompress(_ data: Data) -> [UInt8]? {
        var output = [UInt8](repeating:0,count:4096); var length = uLongf(output.count)
        let code = output.withUnsafeMutableBufferPointer { target in data.withUnsafeBytes { source in uncompress(target.baseAddress!,&length,source.bindMemory(to:UInt8.self).baseAddress!,uLong(data.count)) } }
        guard code == Z_OK else { return nil }; return Array(output.prefix(Int(length)))
    }
    private static func compress(_ bytes: [UInt8]) -> Data? {
        var length = compressBound(uLong(bytes.count)); var output = [UInt8](repeating:0,count:Int(length))
        let code = output.withUnsafeMutableBufferPointer { target in bytes.withUnsafeBufferPointer { source in compress2(target.baseAddress!,&length,source.baseAddress!,uLong(bytes.count),6) } }
        guard code == Z_OK else { return nil }; return Data(output.prefix(Int(length)))
    }
}
