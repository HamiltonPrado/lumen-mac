import Foundation
import Testing
@testable import TubeLimpo

/// Sininho: só os canais com o sininho em "Todas" (estrutura igual à de /feed/channels, sem dados reais)
@Suite("Canais com o sininho")
struct BellTests {
    static func channel(_ id: String, handle: String, name: String, icon: String) -> [String: Any] {
        let states: [[String: Any]] = [("NOTIFICATIONS_ACTIVE", 2), ("NOTIFICATIONS_NONE", 3), ("NOTIFICATIONS_OFF", 0)].map {
            ["stateId": $0.1, "nextStateId": $0.1, "state": ["buttonRenderer": ["icon": ["iconType": $0.0]]]]
        }
        let current = ["NOTIFICATIONS_ACTIVE": 2, "NOTIFICATIONS_NONE": 3, "NOTIFICATIONS_OFF": 0][icon]!
        return ["channelRenderer": [
            "channelId": id, "title": ["simpleText": name],
            "navigationEndpoint": ["browseEndpoint": ["browseId": id, "canonicalBaseUrl": "/@" + handle]],
            "subscribeButton": ["subscribeButtonRenderer": ["notificationPreferenceButton": [
                "subscriptionNotificationToggleButtonRenderer": ["currentStateId": current, "states": states]]]],
        ]]
    }

    @Test("Lê o estado do sininho e o token da página seguinte")
    func parse() {
        let root: [String: Any] = ["contents": [
            Self.channel("UCaaa", handle: "Todas", name: "Canal Todas", icon: "NOTIFICATIONS_ACTIVE"),
            Self.channel("UCbbb", handle: "Personal", name: "Canal Personalizadas", icon: "NOTIFICATIONS_NONE"),
            Self.channel("UCccc", handle: "Nenhuma", name: "Canal Nenhuma", icon: "NOTIFICATIONS_OFF"),
            ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "seguinte"]]]],
        ]]
        let page = AccountAPI.parseBellChannels(root)
        #expect(page.total == 3)
        #expect(page.bell.count == 1)
        #expect(page.next == "seguinte")
        func video(_ path: String?, _ name: String) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: name, meta: "há 2 horas", badge: nil,
                  thumbnail: nil, avatar: nil, progress: nil, channelPath: path)
        }
        #expect(page.bell.contains(video("/@Todas", "")))
        #expect(page.bell.contains(video("/channel/UCaaa", "")))
        #expect(page.bell.contains(video(nil, "Canal Todas")))
        #expect(!page.bell.contains(video("/@Personal", "Canal Personalizadas")))
        #expect(!page.bell.contains(video("/@Nenhuma", "Canal Nenhuma")))
    }

    @Test("Vídeos recentes em várias línguas")
    func recent() {
        func v(_ meta: String) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: "c", meta: meta, badge: nil, thumbnail: nil, avatar: nil, progress: nil)
        }
        for meta in ["1,2 mil visualizações · há 2 horas", "3K views · 15 minutes ago", "93 K visualizaciones · hace 9 horas",
                     "1,8\u{a0}M · hace 5 h", "il y a 3\u{a0}heures", "12\u{a0}k vues · il y a 5\u{a0}h", "il y a 12 min"] {
            #expect(NewVideoNotifier.isRecent(v(meta)), "\(meta)")
        }
        for meta in ["há 2 dias", "3 days ago", "hace 1 m", "il y a 10 m.", "il y a 2\u{a0}j", "hace 2 sem."] {
            #expect(!NewVideoNotifier.isRecent(v(meta)), "\(meta)")
        }
    }
}

@Suite("Fotos dos canais")
struct AvatarTests {
    @Test("Vídeo só com o formato novo da foto (avatar → avatarViewModel)")
    func newAvatarFormat() {
        let root: [String: Any] = ["videoRenderer": [
            "videoId": "dQw4w9WgXcQ",
            "title": ["runs": [["text": "Vídeo"]]],
            "ownerText": ["runs": [["text": "Canal"]]],
            "avatar": ["decoratedAvatarViewModel": ["avatar": ["avatarViewModel": ["image": ["sources": [
                ["url": "https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj", "width": 68, "height": 68]]]]]]],
        ]]
        let v = HomeFeed.parse(root)
        #expect(v.first?.avatar?.absoluteString == "https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj")
    }
}

@Suite("Histórico e fotos por canal")
struct HistoryAvatarTests {
    @Test("Endereço de registo no histórico: só YouTube, com ver=2 e cpn")
    func markURL() {
        let u = WatchHistory.markURL("https://s.youtube.com/api/stats/playback?cl=1&docid=dQw4w9WgXcQ&ver=1")
        let items = URLComponents(url: u!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(items.first { $0.name == "ver" }?.value == "2")
        #expect(items.first { $0.name == "cpn" }?.value?.count == 16)
        #expect(items.first { $0.name == "docid" }?.value == "dQw4w9WgXcQ")
        #expect(WatchHistory.markURL("https://evil.com/api/stats/playback") == nil)
        #expect(WatchHistory.markURL("http://s.youtube.com/api/stats/playback") == nil)
        #expect(WatchHistory.playbackURL(in: ["playbackTracking": ["videostatsPlaybackUrl": ["baseUrl": "https://s.youtube.com/x"]]]) == "https://s.youtube.com/x")
    }

    @Test("Separadores do canal: nomes, ordenações e filas do Início")
    func channelTabs() {
        #expect(HomeFeed.tabName(params: "EgZ2aWRlb3PyBgQKAjoA") == "videos")
        #expect(HomeFeed.tabName(params: "EgZzaG9ydHPyBgUKA5oB") == "shorts")
        #expect(HomeFeed.tabName(params: "EgVwb3N0c_IGBAoCSgA%3D") == "posts")
        #expect(HomeFeed.tabName(params: "lixo") == nil)
        func tab(_ title: String, _ params: String, selected: Bool = false) -> [String: Any] {
            ["tabRenderer": ["title": title, "selected": selected,
                             "endpoint": ["browseEndpoint": ["browseId": "UCx", "params": params]]] as [String: Any]]
        }
        let root: [String: Any] = ["tabs": [tab("Início", "EghmZWF0dXJlZPIGBAoC", selected: true), tab("Vídeos", "EgZ2aWRlb3PyBgQKAjoA"),
                                            tab("Publicações", "EgVwb3N0c_IGBAoCSgA%3D")]]
        let t = HomeFeed.parseChannelTabs(root)
        #expect(t.tabs.map(\.name) == ["featured", "videos"])   // sem publicações
        #expect(t.browseId == "UCx")
        let chips: [String: Any] = ["chips": [
            ["chipViewModel": ["text": "Mais recentes", "selected": true, "tapCommand": ["innertubeCommand": ["continuationCommand": ["token": "a"]]]]],
            ["chipViewModel": ["text": "Populares", "tapCommand": ["innertubeCommand": ["continuationCommand": ["token": "b"]]]]],
        ]]
        let page = HomeFeed.parseChannelTabPage(chips, shorts: false)
        #expect(page.sorts.map(\.title) == ["Mais recentes", "Populares"] && page.sorts.first?.selected == true)
    }

    @Test("Guia: canais subscritos com foto e vídeos novos, só da secção Subscrições")
    func guide() {
        func entry(_ id: String, _ name: String, new: Bool, url: String = "/@x") -> [String: Any] {
            ["guideEntryRenderer": [
                "formattedTitle": ["simpleText": name],
                "navigationEndpoint": ["browseEndpoint": ["browseId": id, "canonicalBaseUrl": url]],
                "thumbnail": ["thumbnails": [["url": "//yt3.ggpht.com/a=s88"]]],
                "presentationStyle": new ? "GUIDE_ENTRY_PRESENTATION_STYLE_NEW_CONTENT" : "GUIDE_ENTRY_PRESENTATION_STYLE_NONE",
            ] as [String: Any]]
        }
        let root: [String: Any] = ["items": [
            ["guideSectionRenderer": ["items": [entry("FEwhat_to_watch", "Início", new: false)]]],
            ["guideSubscriptionsSectionRenderer": ["items": [
                entry("UCaaa", "Canal A", new: true, url: "/@a"),
                ["guideCollapsibleEntryRenderer": ["expandableItems": [entry("UCbbb", "Canal B", new: false, url: "/@b"),
                                                                       entry("UCaaa", "Canal A", new: true, url: "/@a")]]],
                entry("FEchannels", "Todas as subscrições", new: false),
            ]]],
        ]]
        let list = AccountAPI.parseGuide(root)
        #expect(list.map(\.name) == ["Canal A", "Canal B"])
        #expect(list.map(\.hasNew) == [true, false])
        #expect(list.first?.path == "/@a" && list.first?.avatar?.absoluteString == "https://yt3.ggpht.com/a=s88")
    }

    @Test("Filtros da pesquisa: playlists e diretos (os mesmos códigos do site)")
    func searchFilters() {
        #expect(SearchFilter(kind: .playlists).sp == "EgIQAw==")
        #expect(SearchFilter(kind: .live).sp == "EgJAAQ==")
        #expect(SearchFilter(kind: .videos).sp == "EgIQAQ==")
        #expect(SearchFilter(kind: .playlists, length: .long).sp == "EgIQAw==")   // as playlists não têm duração
        #expect(SearchFilter(kind: .channels).sp == nil)
    }

    @Test("Tempo visto: troço, posição, duração e estado")
    func watchtime() {
        let u = WatchHistory.watchtimeURL("https://www.youtube.com/api/stats/watchtime?docid=dQw4w9WgXcQ&cl=1&st=9",
                                          cpn: "abcdefghijklmnop", start: 10, end: 30.5, duration: 213, state: "playing", elapsed: 21, final: false)
        let q = Dictionary(uniqueKeysWithValues: URLComponents(url: u!, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
        #expect(q["st"] == "10.000" && q["et"] == "30.500" && q["cmt"] == "30.500")
        #expect(q["len"] == "213.000" && q["state"] == "playing" && q["ver"] == "2" && q["cpn"] == "abcdefghijklmnop")
        #expect(q["docid"] == "dQw4w9WgXcQ" && q["final"] == nil)
        #expect(WatchHistory.watchtimeURL("https://evil.com/api/stats/watchtime", cpn: "x", start: 0, end: 1, duration: 1,
                                          state: "paused", elapsed: 1, final: true) == nil)
    }

    @Test("Foto de canal procurada: só o mesmo canal")
    func sameChannel() {
        let c = ChannelResult(path: "/@SorrisoMaroto", name: "Sorriso Maroto", handle: "@SorrisoMaroto", subscribers: "", avatar: nil, channelId: "UClqmzNx7-xd-5_MzdSotYKw")
        #expect(AvatarResolver.same(c, "/channel/UClqmzNx7-xd-5_MzdSotYKw"))
        #expect(AvatarResolver.same(c, "/@sorrisomaroto"))
        #expect(!AvatarResolver.same(c, "/channel/UC3rE94rPZnS9wUbAZ1pE9Uw"))
    }

    @Test("Foto: ignora listas de ícones sem endereço")
    func iconListsSkipped() {
        let root: [String: Any] = ["lockupViewModel": [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
            "rendererContext": ["commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "dQw4w9WgXcQ"]]]]],
            "contentImage": ["thumbnailViewModel": ["image": ["sources": [["url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hq.jpg", "width": 480]]]]],
            "metadata": ["lockupMetadataViewModel": [
                "title": ["content": "Vídeo"],
                "image": ["avatarStackViewModel": [
                    "rendererContext": ["x": ["trailingImage": ["sources": [["clientResource": ["imageName": "chevron_right"]]]]]],
                    "avatars": [["avatarViewModel": ["image": ["sources": [["url": "https://yt3.ggpht.com/a=s88-c", "width": 68]]]]]],
                ]],
            ]],
        ]]
        #expect(HomeFeed.parse(root).first?.avatar?.absoluteString == "https://yt3.ggpht.com/a=s88-c")
    }
}

@Suite("Canal a partir da foto")
struct ChannelLabelTests {
    @Test("Nome do canal na descrição de acessibilidade da foto")
    func label() {
        func node(_ s: String) -> Any { ["avatarStackViewModel": ["avatars": [["avatarViewModel": ["a11yLabel": s]]]]] }
        #expect(HomeFeed.channelFromAvatarLabel(node("Ir para o canal Ferrugem")) == "Ferrugem")
        #expect(HomeFeed.channelFromAvatarLabel(node("Go to channel Warner Music Brasil")) == "Warner Music Brasil")
        #expect(HomeFeed.channelFromAvatarLabel(node("Uma descrição qualquer")) == "")
        #expect(HomeFeed.channelFromAvatarLabel(nil) == "")
    }
}
