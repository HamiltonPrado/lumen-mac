import Foundation

extension AdBlock {
    /// Corre no contexto da página, antes do YouTube: remove os anúncios dos dados
    /// do leitor antes de ele os ver (a mesma técnica do uBlock Origin).
    static let pageScript = #"""
    (() => {
      const KEYS = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams'];
      let pending = 0, timer = null;
      if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;
      const report = () => {
        pending++;
        if (timer) return;
        timer = setTimeout(() => {
          window.dispatchEvent(new CustomEvent('tl-removed', { detail: pending }));
          pending = 0; timer = null;
        }, 400);
      };

      const prune = (o, depth = 0) => {
        if (!o || typeof o !== 'object' || depth > 3) return false;
        let hit = false;
        for (const k of KEYS) {
          if (k in o) {
            const v = o[k];
            if (!(Array.isArray(v) && v.length === 0)) hit = true;
            delete o[k];
          }
        }
        for (const k of ['playerResponse', 'response', 'playerConfig']) {
          if (o[k] && typeof o[k] === 'object' && prune(o[k], depth + 1)) hit = true;
        }
        if (Array.isArray(o)) for (const x of o) if (prune(x, depth + 1)) hit = true;
        return hit;
      };

      // --- Forçar H.264: é descodificado pelo hardware do Mac (VP9/AV1 podem ir para o CPU),
      //     o que poupa muita bateria e CPU. Até 1080p continua disponível em H.264.
      const heavyCodec = (t) => /vp0?9|av01/i.test(String(t || ''));
      for (const MS of (window.__tlAllowVP9 ? [] : [window.MediaSource, window.ManagedMediaSource])) {
        if (!MS || !MS.isTypeSupported) continue;
        const orig = MS.isTypeSupported.bind(MS);
        MS.isTypeSupported = (t) => heavyCodec(t) ? false : orig(t);
        const add = MS.prototype && MS.prototype.addSourceBuffer;
        if (add) MS.prototype.addSourceBuffer = function (mime) {
          if (/video/i.test(mime)) document.documentElement.dataset.tlCodec = String(mime).replace(/.*codecs="?([^".]+).*/, '$1');
          return add.apply(this, arguments);
        };
      }
      const origCanPlay = HTMLMediaElement.prototype.canPlayType;
      if (!window.__tlAllowVP9) HTMLMediaElement.prototype.canPlayType = function (t) { return heavyCodec(t) ? '' : origCanPlay.call(this, t); };
      if (!window.__tlAllowVP9 && navigator.mediaCapabilities && navigator.mediaCapabilities.decodingInfo) {
        const origInfo = navigator.mediaCapabilities.decodingInfo.bind(navigator.mediaCapabilities);
        navigator.mediaCapabilities.decodingInfo = (cfg) =>
          heavyCodec(cfg && cfg.video && cfg.video.contentType)
            ? Promise.resolve({ supported: false, smooth: false, powerEfficient: false })
            : origInfo(cfg);
      }

      // --- Ponte do leitor leve: comandos vindos da app (play, seek, volume, velocidade, qualidade)
      if (window.top !== window && location.pathname.startsWith('/embed/')) {
        const P = () => document.getElementById('movie_player');
        const V = () => document.querySelector('video');
        // qualidade preferida: aplicada mal o leitor existe, antes de o vídeo começar (depois, recomeçava do zero)
        const opts = Object.fromEntries((window.name.startsWith('tl;') ? window.name.slice(3) : '').split(';').map((x) => x.split('=')));
        const wanted = opts.q;
        if (wanted) {
          let tries = 0;
          const early = setInterval(() => {
            const p = P();
            if (p && typeof p.setPlaybackQualityRange === 'function') {
              try { p.setPlaybackQualityRange(wanted, wanted); } catch (_) {}
              clearInterval(early);
            } else if (++tries > 400) clearInterval(early);
          }, 10);
        }
        // encher o ecrã: amplia até as faixas pretas saírem. Muitos trailers têm-nas dentro da imagem, por isso
        // medem-se. Uma faixa a sério repete-se sempre igual; uma cena escura ou um fundo preto vão mudando
        let fillTimer = null;
        const fill = (on) => {
          clearInterval(fillTimer); fillTimer = null;
          let bars = 1, hits = 0, samples = 0, told = false;
          const W = 32, H = 90, cv = document.createElement('canvas'); cv.width = W; cv.height = H;
          const cx = cv.getContext('2d', { willReadFrequently: true });
          const step = () => {
            const v = V(), box = P(); if (!v || !box) return;
            if (!on) { v.style.removeProperty('transform'); return; }
            if (!v.videoWidth || !v.offsetWidth) return;
            if (!v.paused || !samples) try {
              cx.drawImage(v, 0, 0, W, H);
              const px = cx.getImageData(0, 0, W, H).data;
              const dark = (y) => { for (let i = y * W * 4; i < (y + 1) * W * 4; i += 4) if (Math.max(px[i], px[i + 1], px[i + 2]) > 24) return false; return true; };
              let top = 0, end = 0;
              while (top < H && dark(top)) top++;
              while (end < H && dark(H - 1 - end)) end++;
              if (top + end < H * 0.5) {
                const m = Math.min(top, end);
                if (m < bars * H - 1) { bars = m / H; hits = 1; } else if (m <= bars * H + 1) { bars = Math.min(bars, m / H); hits++; }
                samples++;
              }
            } catch (_) { bars = 0; hits = samples = 9; }
            const cut = hits >= 5 ? bars : 0;
            const fit = Math.min(v.offsetWidth / v.videoWidth, v.offsetHeight / v.videoHeight);   // a imagem encaixada no elemento
            let zoom = Math.max(1, box.clientWidth / (v.videoWidth * fit), box.clientHeight / (v.videoHeight * fit * (1 - 2 * cut)));
            if (zoom > 1.8) zoom = 1;   // um vídeo ao alto ficava só com o meio
            if (zoom > 1.01) zoom *= 1.004;
            v.style.setProperty('transition', 'transform .3s ease');
            v.style.setProperty('transform', 'scale(' + zoom.toFixed(3) + ')', 'important');
            if (samples >= 8 && !told) { told = true; window.dispatchEvent(new CustomEvent('tl-fill', { detail: zoom.toFixed(3) })); }
          };
          step();
          if (on) fillTimer = setInterval(step, 400);
        };
        if (opts.f === '1') fill(true);
        // faixas de áudio: o fim do código diz o que são (.4 = original, .3 e .10 = dobragens)
        const audioInfo = (t) => { const i = t.getLanguageInfo(); return { id: String(i.getId()), name: String(i.getName()) }; };
        const audioList = () => { try { return P().getAvailableAudioTracks() || []; } catch (_) { return []; } };
        const audioNow = () => { try { return audioInfo(P().getAudioTrack()).id; } catch (_) { return ''; } };
        const setAudio = (test) => {
          try {
            const t = audioList().find((x) => test(audioInfo(x).id));
            if (!t || audioInfo(t).id === audioNow()) return false;
            P().setAudioTrack(t); return true;
          } catch (_) { return false; }
        };
        let audioPicked = false;   // a pessoa escolheu outra neste vídeo: já não se mexe
        const original = () => opts.a === '1' && !audioPicked && setAudio((id) => id.endsWith('.4'));
        // logo que haja faixas, para não se ouvir o começo dobrado
        let audioTries = 0;
        const audioTimer = setInterval(() => {
          if (audioList().length) { original(); clearInterval(audioTimer); }
          else if (++audioTries > 300) clearInterval(audioTimer);
        }, 50);
        const emitAudio = () => {
          try {
            window.dispatchEvent(new CustomEvent('tl-audio', { detail: JSON.stringify({ tracks: audioList().map(audioInfo), current: audioNow() }) }));
          } catch (_) {}
        };
        // ao começar a meio, o leitor às vezes fica preso: tudo carregado, mas o tempo não anda.
        // Um salto de um instante solta-o. (Só com imagem pronta: uma espera por rede não é isto.)
        let stuckAt = -1, stuckFor = 0;
        setInterval(() => {
          const v = V();
          if (!v || v.paused || v.ended || v.seeking || v.readyState < 4 || v.currentTime !== stuckAt) {
            stuckAt = v ? v.currentTime : -1; stuckFor = 0; return;
          }
          if (++stuckFor >= 3) {
            stuckFor = 0;
            document.documentElement.dataset.tlNudges = String((Number(document.documentElement.dataset.tlNudges) || 0) + 1);
            v.currentTime = v.currentTime + 0.05;
          }
        }, 200);
        // legendas: tamanho e fundo escolhidos na app ("tamanho,fundo")
        const styleCaptions = (code) => {
          const [size, bg] = String(code || '').split(',');
          let s = document.getElementById('tl-capstyle');
          if (!s) { s = document.createElement('style'); s.id = 'tl-capstyle'; (document.head || document.documentElement).appendChild(s); }
          s.textContent = bg === 'none'
            ? '.ytp-caption-segment { background: none !important; text-shadow: 0 0 3px #000, 0 0 6px #000, 0 1px 2px #000 !important; } .caption-window { background: none !important; }'
            : bg === 'solid' ? '.ytp-caption-segment { background: #000 !important; }' : '';
          const p = P();
          try { if (p && typeof p.setOption === 'function') p.setOption('captions', 'fontSize', Number(size) || 0); } catch (_) {}
        };
        let capCode = opts.c;
        // o leitor só aceita o tamanho depois de carregar o módulo das legendas
        let capTries = 0;
        const capTimer = setInterval(() => {
          const p = P();
          let ready = false;
          try { ready = !!p && typeof p.getOptions === 'function' && (p.getOptions() || []).includes('captions'); } catch (_) {}
          if (ready) { styleCaptions(capCode); clearInterval(capTimer); }
          else if (++capTries > 600) clearInterval(capTimer);
        }, 100);
        // volume do leitor (0–100) num atributo: o script que relata o estado corre num mundo isolado
        // e não vê as funções do leitor; o volume do <video> vem reduzido pela normalização de som
        setInterval(() => {
          const p = P();
          // o YouTube põe os Shorts a repetir sozinhos e o fim nunca chegava à app: quem decide é ela
          try { if (p && typeof p.getLoopVideo === 'function' && p.getLoopVideo()) p.setLoopVideo(false); } catch (_) {}
          const lv = V(); if (lv && lv.loop) lv.loop = false;
          if (!p || typeof p.getVolume !== 'function') return;
          const el = document.documentElement;
          el.dataset.tlVol = String(p.getVolume());
          el.dataset.tlMuted = typeof p.isMuted === 'function' && p.isMuted() ? '1' : '0';
          // direto: "quanto se pode recuar, atraso em relação à emissão, no momento atual" (segundos)
          let lv2 = '';
          try {
            const d = p.getVideoData();
            if (d && d.isLive) {
              const s = p.getProgressState(), dvr = s.allowSeeking !== false && d.allowLiveDvr !== false;
              const span = Math.max(0, s.seekableEnd - s.seekableStart);
              // enquanto não começa, a posição é 0 e a conta dava meses de atraso
              const behind = s.current > 0 ? Math.min(span, Math.max(0, s.seekableEnd - s.current)) : 0;
              lv2 = [dvr ? Math.round(span) : 0, Math.round(behind * 10) / 10,
                     s.isAtLiveHead ? 1 : 0].join(',');
            }
          } catch (_) {}
          el.dataset.tlLive = lv2;
        }, 250);
        const emitQuality = () => {
          const p = P();
          if (!p || !p.getAvailableQualityLevels) return;
          let live = false;
          try { live = !!(p.getVideoData && p.getVideoData().isLive); } catch (_) {}
          window.dispatchEvent(new CustomEvent('tl-quality', { detail: JSON.stringify({
            levels: p.getAvailableQualityLevels() || [], current: p.getPlaybackQuality ? p.getPlaybackQuality() : '', live }) }));
        };
        const emitCaptions = () => {
          const p = P();
          if (!p || typeof p.getOption !== 'function') return;
          let list = [], cur = null;
          try { list = p.getOption('captions', 'tracklist', { includeAsr: true }) || []; } catch (_) {}
          try { cur = p.getOption('captions', 'track') || null; } catch (_) {}
          window.dispatchEvent(new CustomEvent('tl-captions', { detail: JSON.stringify({
            tracks: list.map((t) => ({ code: t.languageCode || '', name: t.displayName || t.languageName || t.languageCode || '',
                                       kind: t.kind || '', vss: t.vss_id || '' })),
            current: (cur && cur.languageCode) || '' }) }));
        };
        window.addEventListener('message', (e) => {
          const d = e.data;
          if (!d || d.tl !== 'cmd') return;
          const p = P(), v = V();
          const has = (m) => p && typeof p[m] === 'function';
          switch (d.op) {
            case 'play': has('playVideo') ? p.playVideo() : v && v.play(); break;
            case 'pause': has('pauseVideo') ? p.pauseVideo() : v && v.pause(); break;
            case 'seek': has('seekTo') ? p.seekTo(d.v, true) : v && (v.currentTime = d.v); break;
            case 'volume':
              if (has('setVolume')) { p.setVolume(Math.round(d.v * 100)); d.v > 0 ? p.unMute() : p.mute(); }
              else if (v) { v.volume = d.v; v.muted = d.v === 0; }
              break;
            case 'mute': has('mute') ? p.mute() : v && (v.muted = true); break;
            case 'unmute': has('unMute') ? p.unMute() : v && (v.muted = false); break;
            case 'rate': has('setPlaybackRate') ? p.setPlaybackRate(d.v) : v && (v.playbackRate = d.v); break;
            case 'step':   // imagem a imagem (o YouTube não diz os fps: conta com 30)
              if (v && v.paused) v.currentTime = Math.min(Math.max(0, v.currentTime + d.v / 30), v.duration || 1e9);
              break;
            case 'quality':
              if (has('setPlaybackQualityRange')) p.setPlaybackQualityRange(d.v, d.v);
              setTimeout(emitQuality, 1200); break;
            case 'quality?': emitQuality(); emitCaptions(); emitAudio(); break;
            case 'fill': fill(!!d.v); break;
            case 'audio':
              audioPicked = true;
              setAudio((id) => id === d.v);
              setTimeout(() => { emitAudio(); emitCaptions(); }, 700); break;
            case 'ui': document.documentElement.classList.toggle('tl-controls', !!d.v);   // barra da app visível: as legendas sobem
              document.documentElement.classList.toggle('tl-tray', d.v === 2); break;
            case 'captions':
              try {
                if (!d.v) { p.setOption('captions', 'track', {}); if (has('unloadModule')) p.unloadModule('captions'); }
                else { if (has('loadModule')) p.loadModule('captions'); p.setOption('captions', 'track', { languageCode: d.v }); }
              } catch (_) {}
              setTimeout(() => styleCaptions(capCode), 400);
              setTimeout(emitCaptions, 700); break;
            case 'capstyle': capCode = String(d.v); styleCaptions(capCode); break;
            case 'behind':   // direto: d.v segundos atrás da emissão (o tempo do <video> não serve: é outra contagem)
              try { const s = p.getProgressState(); p.seekTo(Math.max(s.seekableStart, s.seekableEnd - d.v), true); } catch (_) {}
              break;
            case 'live':
              try { has('seekTo') && p.seekTo(has('getDuration') ? p.getDuration() : 1e9, true); }
              catch (_) { if (v && v.seekable.length) v.currentTime = v.seekable.end(v.seekable.length - 1); }
              break;
          }
        });
        // "A tocar" do sistema (criado pelo WebKit): ±10 s e "seguinte" vão para a lista "A seguir" da app.
        // Volta a aplicar quando o vídeo começa, porque o leitor do YouTube pode substituir as ações.
        const setupSession = () => {
          if (window.__tlPreview || !('mediaSession' in navigator)) return;
          const ms = navigator.mediaSession;
          const act = (a, h) => { try { ms.setActionHandler(a, h); } catch (_) {} };
          act('seekbackward', (d) => { const x = V(); if (x) x.currentTime = Math.max(0, x.currentTime - ((d && d.seekOffset) || 10)); });
          act('seekforward', (d) => { const x = V(); if (x) x.currentTime = Math.min(x.duration || 1e9, x.currentTime + ((d && d.seekOffset) || 10)); });
          act('nexttrack', () => window.dispatchEvent(new CustomEvent('tl-next')));
          act('previoustrack', () => window.dispatchEvent(new CustomEvent('tl-prev')));
        };
        setupSession();
        setTimeout(setupSession, 3000);
        document.addEventListener('play', setupSession, true);

        setTimeout(() => { emitQuality(); emitCaptions(); emitAudio(); }, 2500);
        setTimeout(() => { emitQuality(); emitCaptions(); emitAudio(); }, 6000);
        // com um arranque lento, aos 6 s ainda não havia lista de qualidades: pede-se outra vez quando começa mesmo
        document.addEventListener('playing', () => { original(); setTimeout(() => { emitQuality(); emitCaptions(); emitAudio(); }, 800); }, { capture: true, once: true });
      }

      const origParse = JSON.parse;
      JSON.parse = function () {
        const r = origParse.apply(this, arguments);
        try { if (prune(r)) report(); } catch (e) {}
        return r;
      };

      const origJson = Response.prototype.json;
      Response.prototype.json = function () {
        return origJson.apply(this, arguments).then(r => { try { if (prune(r)) report(); } catch (e) {} return r; });
      };

      let ipr;
      try {
        Object.defineProperty(window, 'ytInitialPlayerResponse', {
          configurable: true,
          get() { return ipr; },
          set(v) { try { if (prune(v)) report(); } catch (e) {} ipr = v; },
        });
      } catch (e) {}
    })();
    """#
}
