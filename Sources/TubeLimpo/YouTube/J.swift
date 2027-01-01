import Foundation

/// Ajudantes para percorrer o JSON do YouTube.
enum J {
    /// Links de fotos de canal (yt3.ggpht.com / googleusercontent.com) dentro de um nó, por ordem
    static func photoURLs(in node: Any) -> [URL] {
        all("url", in: node).compactMap { $0 as? String }
            .filter { $0.contains("ggpht.com") || $0.contains("googleusercontent.com") }
            .compactMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
    }
    /// O objeto JSON que começa logo a seguir a este texto. Contam-se as chavetas: o que vem depois dele muda de página para página.
    static func object(after marker: String, in text: String) -> [String: Any]? {
        guard let r = text.range(of: marker) else { return nil }
        let bytes = text[r.upperBound...].utf8
        var depth = 0, inString = false, escaped = false, end = bytes.startIndex
        for i in bytes.indices {
            let b = bytes[i]
            if escaped { escaped = false; continue }
            if inString {
                if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inString = false }
                continue
            }
            if b == UInt8(ascii: "\"") { inString = true }
            else if b == UInt8(ascii: "{") { depth += 1 }
            else if b == UInt8(ascii: "}") { depth -= 1; if depth == 0 { end = bytes.index(after: i); break } }
            else if depth == 0 { return nil }
        }
        return try? JSONSerialization.jsonObject(with: Data(bytes[..<end])) as? [String: Any]
    }

    static func first(_ key: String, in node: Any) -> Any? {
        if let d = node as? [String: Any] {
            if let v = d[key] { return v }
            for v in d.values { if let f = first(key, in: v) { return f } }
        } else if let a = node as? [Any] {
            for v in a { if let f = first(key, in: v) { return f } }
        }
        return nil
    }
    static func all(_ key: String, in node: Any) -> [Any] {
        var out: [Any] = []
        func go(_ n: Any) {
            if let d = n as? [String: Any] { if let v = d[key] { out.append(v) }; d.values.forEach(go) }
            else if let a = n as? [Any] { a.forEach(go) }
        }
        go(node)
        return out
    }
    static func runs(_ any: Any?) -> String {
        guard let d = any as? [String: Any] else { return "" }
        if let s = d["simpleText"] as? String { return s }
        return (d["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
    }
}
