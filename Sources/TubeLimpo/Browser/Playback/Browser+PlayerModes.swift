import SwiftUI

// MARK: - Só áudio

/// Modo só áudio: a imagem fica tapada pela capa do vídeo e o YouTube manda a qualidade mais baixa,
/// para gastar menos rede e bateria a ouvir música ou podcasts.
extension Browser {
    /// Qualidade mais baixa disponível (a lista vem da melhor para a pior)
    var lowestQuality: String? { player.qualities.last }

    /// Ninguém está a ver a imagem: só áudio, ou o modo música com a capa por cima
    var pictureHidden: Bool { audioOnly || musicShown }

    func toggleAudioOnly() {
        withAnimation(.smooth(duration: 0.3)) { audioOnly.toggle() }
        pictureHiddenChanged()
        showToast(audioOnly ? L("Só áudio: imagem desligada") : L("Imagem ligada"))
    }

    /// Baixa a qualidade enquanto a imagem está tapada e repõe-na quando volta a ver-se
    func pictureHiddenChanged() {
        guard pictureHidden != pictureSaving else { return }
        pictureSaving = pictureHidden
        if pictureHidden {
            qualityBeforeAudio = player.quality
            if let low = lowestQuality, low != player.quality { setQuality(low) }
        } else {
            restorePicture()
        }
    }

    func restorePicture() {
        let before = qualityBeforeAudio
        qualityBeforeAudio = nil
        if let q = before, !q.isEmpty, q != lowestQuality, player.qualities.contains(q) { setQuality(q); return }
        // o vídeo já começou tapado: a preferida, ou 1080p em automático (a melhor de todas podia ser 4K)
        let order = Self.qualityOrder, cap = order.firstIndex(of: startQuality ?? "hd1080") ?? order.count
        if let q = player.qualities.first(where: { (order.firstIndex(of: $0) ?? order.count) <= cap }) { setQuality(q) }
    }
}

// MARK: - "A seguir" em ecrã inteiro

extension Browser {
    var trayVideos: [Video] { lightVideo.map { Array(upNext(excluding: $0.id).prefix(20)) } ?? [] }

    var trayAvailable: Bool {
        playerFullscreen && !shortsMode && !couchMode && !musicShown && !miniPlayer && !isCastingYouTube && nextVideo != nil
    }

    func toggleTray() {
        guard trayChoice != nil || trayAvailable else { return }
        if trayChoice == nil {   // quem está a escolher não quer que a contagem mude o vídeo sozinha
            countdownTask?.cancel()
            countdown = nil
        }
        withAnimation(.smooth(duration: 0.3)) { trayChoice = trayChoice == nil ? 0 : nil }
    }

    func moveTray(_ d: Int) {
        guard let c = trayChoice else { return }
        withAnimation(.smooth(duration: 0.15)) { trayChoice = min(max(0, c + d), max(0, trayVideos.count - 1)) }
    }

    func openFromTray(_ i: Int) {
        let list = trayVideos
        guard list.indices.contains(i) else { return }
        withAnimation(.smooth(duration: 0.25)) { trayChoice = nil }
        cancelUpcoming()
        open(list[i], keepPlace: true)
    }

    /// Teclas com a fila aberta; as outras continuam a ser do leitor
    func handleTrayKey(_ code: UInt16) -> Bool {
        guard let c = trayChoice else { return false }
        switch code {
        case 123: moveTray(-1)
        case 124: moveTray(1)
        case 36, 76: openFromTray(c)
        case 53: toggleTray()
        default: return false
        }
        return true
    }
}

// MARK: - Chat dos diretos

extension Browser {
    /// O vídeo aberto é um direto (pelo leitor ou pela etiqueta "EM DIRETO" do cartão)
    var isLiveNow: Bool {
        guard let v = lightVideo else { return false }
        return liveVideoId == v.id || v.badge == "EM DIRETO"
    }

    /// Em ecrã inteiro a escolha é à parte: quem quer só o vídeo aí pode manter o chat na janela
    var liveChatShown: Bool {
        guard hasChat else { return false }
        let window = isLiveNow ? showLiveChat : showReplayChat
        return playerFullscreen ? !couchMode && (fullscreenChat ?? window) : window
    }

    /// Há chat para mostrar: um direto a decorrer, ou uma repetição com o chat gravado
    var hasChat: Bool { !shortsMode && (isLiveNow || chatReplay != nil) }

    func setLiveChatVisible(_ on: Bool) {
        if playerFullscreen {
            withAnimation(.smooth(duration: 0.25)) { fullscreenChat = on }
            TestMode.defaults.set(on, forKey: Pref.fullscreenChat)
            return
        }
        if !isLiveNow {
            withAnimation(.smooth(duration: 0.25)) { showReplayChat = on }
            TestMode.defaults.set(on, forKey: Pref.replayChat)
            return
        }
        withAnimation(.smooth(duration: 0.25)) { showLiveChat = on }
        UserDefaults.standard.set(on, forKey: Pref.showLiveChat)
    }
}
