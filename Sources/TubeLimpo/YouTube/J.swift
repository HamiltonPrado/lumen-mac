import Foundation

/// Ajudantes para percorrer o JSON do YouTube.
enum J {
    /// Links de fotos de canal (yt3.ggpht.com / googleusercontent.com) dentro de um nó, por ordem
    static func photoURLs(in node: Any) -> [URL] {
        all("url", in: node).compactMap { $0 as? String }
            .filter { $0.contains("ggpht.com") || $0.contains("googleusercontent.com") }
            .compactMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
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
