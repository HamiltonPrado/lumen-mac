import Foundation

enum AdBlock {
    /// Bloqueio ao nível da rede (formato WebKit Content Blocker, igual ao do Safari).
    static let networkRules: String = {
        let blocked = [
            #"^https?://([^/]+\.)?doubleclick\.net/"#,
            #"^https?://([^/]+\.)?googlesyndication\.com/"#,
            #"^https?://([^/]+\.)?googleadservices\.com/"#,
            #"^https?://([^/]+\.)?google-analytics\.com/"#,
            #"^https?://([^/]+\.)?googletagmanager\.com/"#,
            #"^https?://([^/]+\.)?googletagservices\.com/"#,
            #"^https?://imasdk\.googleapis\.com/"#,
            #"^https?://([^/]+\.)?adservice\.google\."#,
            #"^https?://([^/]+\.)?youtube\.com/pagead/"#,
            #"^https?://([^/]+\.)?youtube\.com/api/stats/ads"#,
            #"^https?://([^/]+\.)?youtube\.com/ptracking"#,
            #"^https?://([^/]+\.)?youtube\.com/get_midroll_"#,
            #"^https?://([^/]+\.)?youtube\.com/pcs/activeview"#,
            #"^https?://([^/]+\.)?youtube\.com/youtubei/v1/log_event"#,
            #"^https?://([^/]+\.)?youtube\.com/generate_204"#,
        ]
        let rules = blocked.map { ["trigger": ["url-filter": $0], "action": ["type": "block"]] }
        let data = try! JSONSerialization.data(withJSONObject: rules)
        return String(data: data, encoding: .utf8)!
    }()
}
