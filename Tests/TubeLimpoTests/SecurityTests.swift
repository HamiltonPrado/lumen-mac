import CryptoKit
import Foundation
import Testing
@testable import TubeLimpo

/// Proteções: endereços, identificadores e origens que chegam do YouTube ou de páginas
@Suite("Segurança")
struct SecurityTests {
    @Test("Os cookies só vão para www.youtube.com")
    func youtubePaths() {
        #expect(HomeFeed.youtubeURL("/@RickAstleyYT")?.host() == "www.youtube.com")
        #expect(HomeFeed.youtubeURL("/feed/history")?.absoluteString == "https://www.youtube.com/feed/history")
        for bad in ["@evil.com/x", "//evil.com/x", "evil.com", "", ".evil.com/", "/\\evil.com", ":80@evil.com/"] {
            #expect(HomeFeed.youtubeURL(bad) == nil, "\(bad)")
        }
    }

    @Test("Só o YouTube e o início de sessão abrem dentro da app")
    func internalSites() {
        for ok in ["https://www.youtube.com/feed/history", "https://m.youtube.com/", "https://youtu.be/dQw4w9WgXcQ", "about:blank",
                   "https://accounts.google.com/ServiceLogin", "https://accounts.google.pt/x", "https://accounts.google.co.uk/x",
                   "https://accounts.google.com.br/x", "https://accounts.youtube.com/accounts/SetSID", "https://consent.google.com/m",
                   "https://consent.youtube.com/m", "https://player.tubelimpo.local/watch/x", "https://www.google.com/sorry/index"] {
            #expect(TrustedSites.isInternal(URL(string: ok)!), "\(ok)")
        }
        for bad in ["https://accounts.google.evil.com/ServiceLogin", "https://accounts.google.com.evil.com/", "https://accounts.google.evil/",
                    "https://sites.google.com/view/x", "https://docs.google.com/forms/x", "https://script.googleusercontent.com/x",
                    "https://notyoutube.com/", "https://youtube.com.evil.com/", "https://www.google.com/url?q=https://evil.com",
                    "https://www.google.com/amp/s/evil.com", "https://accounts.google.com@evil.com/"] {
            #expect(!TrustedSites.isInternal(URL(string: bad)!), "\(bad)")
            #expect(!TrustedSites.isGoogleLogin(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Só endereços web saem para o navegador")
    func webOnly() {
        #expect(TrustedSites.isWeb(URL(string: "https://example.com")!))
        #expect(TrustedSites.isWeb(URL(string: "HTTP://example.com/x")!))
        for bad in ["file:///etc/hosts", "smb://servidor/pasta", "x-apple.systempreferences:x", "lumen://watch/x", "javascript:alert(1)", "https:"] {
            #expect(!TrustedSites.isWeb(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Links da descrição que não são da web ficam de fora")
    func descriptionLinks() {
        func info(_ q: String) -> WatchInfo {
            CommentsAPI.parseInfo(["videoSecondaryInfoRenderer": ["attributedDescription": ["content": "um link", "commandRuns": [
                ["startIndex": 3, "length": 4, "onTap": ["innertubeCommand": ["urlEndpoint": ["url": "https://www.youtube.com/redirect?q=" + q]]]],
            ]]]] as [String: Any], videoId: "dQw4w9WgXcQ")
        }
        #expect(info("https%3A%2F%2Fexample.com%2Fa").runs.first?.url.absoluteString == "https://example.com/a")
        for bad in ["smb%3A%2F%2Fservidor%2Fpasta", "file%3A%2F%2F%2Fetc%2Fhosts", "lumen%3A%2F%2Fwatch%2FdQw4w9WgXcQ"] {
            #expect(info(bad).runs.isEmpty, "\(bad)")
        }
    }

    @Test("Num redirecionamento para outro site, a sessão não vai")
    func redirects() {
        func after(_ from: String, _ to: String) -> URLRequest {
            var r = URLRequest(url: URL(string: to)!)
            r.setValue("a=1", forHTTPHeaderField: "Cookie"); r.setValue("x", forHTTPHeaderField: "Authorization")
            r.setValue("pt", forHTTPHeaderField: "Accept-Language")
            return SessionRequests.redirected(r, from: URL(string: from))
        }
        #expect(after("https://www.youtube.com/a", "https://m.youtube.com/b").value(forHTTPHeaderField: "Cookie") == "a=1")
        for bad in ["https://evil.com/", "http://www.youtube.com/", "https://notyoutube.com/", "https://accounts.google.com/x"] {
            let r = after("https://www.youtube.com/a", bad)
            #expect(r.value(forHTTPHeaderField: "Cookie") == nil && r.value(forHTTPHeaderField: "Authorization") == nil, "\(bad)")
            #expect(r.value(forHTTPHeaderField: "Accept-Language") == "pt")
        }
    }

    @Test("Identificadores de vídeo e de playlist")
    func ids() {
        #expect(Browser.isVideoId("dQw4w9WgXcQ"))
        #expect(Browser.isVideoId("a-b_c123456"))
        for bad in ["dQw4w9WgXc", "dQw4w9WgXcQQ", "abc\"><scrip", "dQw4w9WgX'Q", "dQw4w9WgX Q", "ñQw4w9WgXcQ"] {
            #expect(!Browser.isVideoId(bad), "\(bad)")
        }
        #expect(Browser.isPlaylistId("PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG"))
        #expect(Browser.isPlaylistId("WL"))
        #expect(!Browser.isPlaylistId("PL\"><script>"))
        #expect(!Browser.isPlaylistId(""))
    }

    @Test("Só o YouTube e o leitor leve falam com a app")
    func origins() {
        for ok in ["www.youtube.com", "youtube.com", "m.youtube.com", "player.tubelimpo.local", "www.youtube-nocookie.com"] {
            #expect(Browser.isTrustedOrigin(ok), "\(ok)")
        }
        for bad in ["evilyoutube.com", "youtube.com.evil.com", "doubleclick.net", "googleads.g.doubleclick.net", ""] {
            #expect(!Browser.isTrustedOrigin(bad), "\(bad)")
        }
    }

    @Test("Atualizações só do repositório do Lumen")
    func updates() {
        let ok = URL(string: "https://github.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg")!
        #expect(UpdateChecker.isFromRepo(ok, under: "/releases/download/"))
        for bad in ["http://github.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://github.com/outro/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://github.com.evil.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://evil.com/HamiltonPrado/lumen-mac/releases/download/x.dmg"] {
            #expect(!UpdateChecker.isFromRepo(URL(string: bad)!, under: "/releases/download/"), "\(bad)")
        }
    }

    @Test("Atualizações só com a assinatura do Lumen")
    func signedUpdates() throws {
        let mine = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        let pub = mine.publicKey.rawRepresentation.base64EncodedString(), file = Data("dmg".utf8)
        func sig(_ k: Curve25519.Signing.PrivateKey) throws -> Data { Data((try k.signature(for: file).base64EncodedString() + "\n").utf8) }
        #expect(UpdateChecker.isSigned(file, signature: try sig(mine), key: pub))
        #expect(!UpdateChecker.isSigned(Data("dmG".utf8), signature: try sig(mine), key: pub))
        #expect(!UpdateChecker.isSigned(file, signature: try sig(other), key: pub))
        for bad in ["", "não é base64", "AAAA"] { #expect(!UpdateChecker.isSigned(file, signature: Data(bad.utf8), key: pub)) }
        // a chave que vai na app é válida, e não aceita a de outros
        #expect(Data(base64Encoded: UpdateChecker.publicKey)?.count == 32)
        #expect(!UpdateChecker.isSigned(file, signature: try sig(mine)))
        // um DMG sem .sig não serve; o .sig não passa por DMG
        let url = "https://github.com/HamiltonPrado/lumen-mac/releases/download/v9/Lumen-9.dmg"
        let assets: [[String: Any]] = [["name": "Lumen-9.dmg.sig", "browser_download_url": url + ".sig"], ["name": "Lumen-9.dmg", "browser_download_url": url]]
        #expect(UpdateChecker.asset(".dmg", in: assets)?.absoluteString == url)
        #expect(UpdateChecker.asset(".dmg.sig", in: assets)?.absoluteString == url + ".sig")
        #expect(UpdateChecker.asset(".dmg.sig", in: [assets[1]]) == nil)
    }
}

@Suite("Auditoria de segurança", .serialized)
struct AuditTests {
    @Test("Os pedidos com sessão não ficam em disco")
    func noCache() {
        let c = SessionRequests.session.configuration
        #expect(c.urlCache == nil && c.httpCookieStorage == nil)
    }

    @Test("Um tempo absurdo não fecha a app", .timeLimit(.minutes(1)))
    @MainActor func hugeNumbers() {
        for bad in ["1e300", "1e6", "inf", "nan", "-5", "999h9999m999999s"] { #expect(Browser.seconds(bad) == nil, "\(bad)") }
        #expect(Browser.seconds("1h2m3s") == 3723 && Browser.seconds("90") == 90)
        #expect(Browser.youtubeLink(in: "https://youtu.be/dQw4w9WgXcQ?t=1e300") == .video(id: "dQw4w9WgXcQ", list: nil, start: nil))
        for s in [1e300, .infinity, .nan, -1] { #expect(PlayerState.clock(s) == "0:00") }
        #expect(PlayerState.clock(3723) == "1:02:03")
        #expect(PlayerState.seconds(clock: "9223372036854775807:00") == nil && PlayerState.seconds(clock: "1:02:03") == 3723)
        let p = PlayerState()
        p.apply(["t": 12.0, "d": 200.0]); p.apply(["t": 1e300, "d": 1e300, "buf": Double.infinity]); p.applyLive("1e300,1e300,0")
        #expect(p.time == 12 && p.duration == 200 && p.buffered == 0 && p.liveWindow == 0)
        // campo 1 com um tamanho negativo (varint de 10 bytes)
        let raw = Data([0x0a] + [UInt8](repeating: 0x80, count: 9) + [0x01, 0x41])
        #expect(AccountAPI.commentId(inReplyParams: raw.base64EncodedString()) == nil)
        #expect(!HomeFeed.shortSequenceParams(for: String(repeating: "a", count: 400)).isEmpty)
        let big = "9223372036854775807"
        #expect(Storyboard.parse("https://i.ytimg.com/$L/$N|160#90#\(big)#\(big)#\(big)#1#M$M#s") == nil)
        #expect(Storyboard.parse("https://i.ytimg.com/$L/$N|160#90#100#5#5#2000#M$M#s")?.frame(at: 1e300) == nil)
    }

    @Test("As TVs só podem dar endereços da rede local")
    func localOnly() {
        for ok in ["http://192.168.1.20:8060/dial", "http://10.0.0.5/", "http://172.16.0.1/", "http://172.31.2.3/", "http://169.254.1.1:80/x"] {
            #expect(LocalDevice.isAllowed(URL(string: ok)!), "\(ok)")
        }
        for bad in ["http://127.0.0.1:8080/", "http://localhost/", "http://evil.com/", "https://192.168.1.20/", "file:///etc/passwd",
                    "http://172.32.0.1/", "http://8.8.8.8/", "http://0.0.0.0/", "http://192.168.1.20.evil.com/", "http://010.0.0.1/",
                    "http://192.168.1/", "http://[::1]/", "http://192.168.1.20@evil.com/"] {
            #expect(!LocalDevice.isAllowed(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Um aviso da TV que nunca acaba não enche a memória")
    func endlessMessage() {
        var s = LoungeStream()
        for _ in 0...LoungeStream.maxMessage { _ = s.feed(UInt8(ascii: "[")) }
        #expect(s.tooLong)
    }

    @Test("Cada conta tem os seus dados; a principal fica com os antigos")
    @MainActor func perAccount() {
        #expect(Accounts.key("personalLibrary", Accounts.defaultId) == "personalLibrary")
        #expect(Accounts.key("personalLibrary", "A") != Accounts.key("personalLibrary", "B"))
    }
}
