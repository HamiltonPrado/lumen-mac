import Foundation

extension AdBlock {
    /// CSS (design limpo + esconder anúncios) e rede de segurança que salta anúncios de vídeo.
    static let cleanupScript = #"""
    (() => {
      if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;
      const post = (n) => { try { window.webkit.messageHandlers.tubelimpo.postMessage({ removed: n }); } catch (e) {} };
      window.addEventListener('tl-removed', (e) => post(Number(e.detail) || 1));

      if (window.top === window) {
        // Páginas completas: um clique num vídeo abre o leitor leve da app (menos RAM).
        // (O YouTube navega sem recarregar, por isso a app não veria a mudança de outra forma.)
        document.addEventListener('click', (e) => {
          if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey) return;
          const a = e.target.closest && e.target.closest('a[href*="/watch?v="], a[href^="/watch"], a[href^="/@"], a[href^="/channel/"]');
          if (!a || a.closest('#movie_player')) return;
          const href = new URL(a.getAttribute('href'), location.href);
          // já estamos neste canal (separadores dentro do site completo): deixa o YouTube navegar
          if (!href.pathname.startsWith('/watch') && location.pathname.startsWith(href.pathname.split('/').slice(0, 2).join('/'))) return;
          e.preventDefault(); e.stopImmediatePropagation();
          const kind = href.pathname.startsWith('/watch') ? 'watch' : 'channel';
          try { window.webkit.messageHandlers.tubelimpo.postMessage({ [kind]: href.href }); } catch (_) {}
        }, true);
      } else {
        // Leitor leve (iframe): a app desenha os controlos; aqui só se relata o estado do vídeo
        const send = (o) => { try { window.webkit.messageHandlers.tubelimpo.postMessage(o); } catch (_) {} };
        let lastState = '';
        const serial = Number((/;n=(\d+)/.exec(window.name) || [])[1]) || 0;   // qual dos leitores abertos é este
        const report = () => {
          const v = document.querySelector('video');
          if (!v) return;
          // AirPlay: há televisões/colunas disponíveis? (o WebKit avisa por evento)
          if (!v.__tlAir) {
            v.__tlAir = true;
            v.addEventListener('webkitplaybacktargetavailabilitychanged', (e) => { window.__tlAirAvail = e.availability === 'available'; });
          }
          const b = v.buffered;
          // volume do leitor do YouTube (0–100), não o do <video>: esse vem reduzido pela normalização de som
          // (100 % aparece como 0,89), e a barra de volume saltava para trás depois de mexer
          // (o script da página escreve-o em data-tl-vol / data-tl-muted)
          const ds = document.documentElement.dataset;
          const apiVol = ds.tlVol === undefined ? NaN : Number(ds.tlVol);
          const vol = isFinite(apiVol) ? Math.round(apiVol) / 100 : Math.round(v.volume * 100) / 100;
          const muted = ds.tlMuted === undefined ? v.muted : ds.tlMuted === '1';
          const st = {
            n: serial,
            t: Math.round(v.currentTime * 10) / 10,
            d: isFinite(v.duration) ? Math.round(v.duration * 10) / 10 : 0,
            buf: b.length ? Math.round(b.end(b.length - 1)) : 0,
            paused: v.paused, ended: v.ended, vol: vol, muted: muted,
            rate: v.playbackRate, waiting: !v.paused && v.readyState < 3,
            live: v.duration === Infinity || !!ds.tlLive, dvr: ds.tlLive || '', // NaN = ainda a carregar, não é direto
            ad: !!document.querySelector('.ad-showing'),
            air: !!v.webkitCurrentPlaybackTargetIsWireless, airAvail: !!window.__tlAirAvail,
          };
          const key = JSON.stringify(st);
          if (key !== lastState) { lastState = key; send({ player: st }); }
        };
        setInterval(report, 250);
        window.addEventListener('tl-quality', (e) => send({ quality: String(e.detail) }));
        window.addEventListener('tl-fill', (e) => send({ fill: Number(e.detail) || 1 }));
        window.addEventListener('tl-audio', (e) => send({ audio: String(e.detail) }));
        window.addEventListener('tl-captions', (e) => send({ captions: String(e.detail) }));
        window.addEventListener('tl-next', () => send({ next: 1 }));   // tecla "seguinte" / AirPods
        window.addEventListener('tl-prev', () => send({ prev: 1 }));   // tecla "anterior"
        const hideUI = document.createElement('style');
        hideUI.textContent = `
          .ytp-chrome-top, .ytp-chrome-bottom, .ytp-gradient-top, .ytp-gradient-bottom, .ytp-pause-overlay,
          .ytp-watermark, .ytp-show-cards-title, .ytp-large-play-button, .ytp-ce-element, .ytp-cards-teaser,
          .ytp-cards-button, .ytp-paid-content-overlay, .ytp-impression-link, .ytp-youtube-button,
          .ytp-endscreen-content, .ytp-endscreen-previous, .ytp-endscreen-next, .ytp-title, .ytp-overflow-button,
          .ytp-contextmenu, .ytp-popup, .ytp-tooltip, .ytp-bezel, .ytp-bezel-text-wrapper,
          /* interface nova (estilo móvel) do leitor incorporado */
          .ytPlayerControlsContainerHost, .player-controls-top, .player-controls-background-container,
          .fullscreen-controls, .fullscreen-action-menu, .quick-actions-wrapper, .new-controls,
          ytm-paid-content-overlay-renderer, embedded-player-video-details, .ytmVideoInfoHost,
          ytm-fullscreen-related-videos-entry-point-view-model, ytm-endscreen-video-renderer,
          /* ecrã final do YouTube (escurecia o vídeo no fim): a app mostra o seu próprio "A seguir" */
          .html5-endscreen, .ytp-autonav-endscreen, .ytp-autonav-endscreen-countdown-overlay, .ytp-ce-shadow,
          .ytp-videowall-still, .ytp-endscreen-content, .ytp-player-content.ytp-iv-player-content
          { display: none !important; }
          .ended-mode .html5-video-container, .ended-mode video { opacity: 1 !important; filter: none !important; }
          .html5-video-player { background: #000 !important; cursor: default !important; }
          /* legendas sobem quando a barra de controlos da app aparece, para não ficarem tapadas */
          /* (com z-index próprio: ao subir, o transform punha-as por trás do vídeo) */
          .ytp-caption-window-container { z-index: 50 !important; transition: transform .25s cubic-bezier(.25,.1,.25,1); }
          .tl-controls .ytp-caption-window-container { transform: translateY(-108px); }
          .tl-tray .ytp-caption-window-container { transform: translateY(-330px); }
        `;
        (document.head || document.documentElement).appendChild(hideUI);

        // Picture in Picture a pedido da app
        window.addEventListener('message', (e) => {
          if (!e.data || e.data.tl !== 'pip') return;
          const v = document.querySelector('video');
          if (v && v.webkitSupportsPresentationMode && v.webkitSupportsPresentationMode('picture-in-picture'))
            v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture');
        });
      }
      const CSS = `
        /* ============ design estilo Apple ============ */
        /* Escala: espaçamento 4/8/12/16/24/32/40 · tipo 13/15/22/28 · raio 12 (cartões) / 20 (leitor) */

        /* -- tema: claro por omissão, escuro quando o YouTube está escuro (segue o sistema) -- */
        html {
          --tl-bg: #fafafb; --tl-bg-rgb: 250,250,251; --tl-fg: 0,0,0;
          --tl-title: #1d1d1f; --tl-secondary: rgba(60,60,67,.62);
          --tl-sel-bg: #1d1d1f; --tl-sel-fg: #fff;
          --tl-menu: rgba(250,250,252,.86); --tl-solid: #e5e5ea;
        }
        html[dark] {
          --tl-bg: #000; --tl-bg-rgb: 0,0,0; --tl-fg: 255,255,255;
          --tl-title: #f5f5f7; --tl-secondary: rgba(235,235,245,.6);
          --tl-sel-bg: #f5f5f7; --tl-sel-fg: #000;
          --tl-menu: rgba(30,30,32,.86); --tl-solid: #2c2c2e;
        }

        /* -- estrutura: a app tem os próprios separadores e pesquisa -- */
        #masthead-container, ytd-masthead, tp-yt-app-drawer#guide, ytd-mini-guide-renderer,
        #guide-button, ytd-guide-renderer, #frosted-glass { display: none !important; }
        ytd-app { --ytd-masthead-height: 60px !important; --ytd-toolbar-height: 60px !important; }
        ytd-app[guide-persistent-and-visible] ytd-page-manager.ytd-app,
        ytd-app ytd-page-manager.ytd-app { margin-left: 0 !important; }

        /* efeito de margem: o conteúdo desvanece por baixo da barra de vidro (sem linha dura) */
        ytd-app::before {
          content: ""; position: fixed; inset: 0 0 auto 0; height: 76px; z-index: 2000; pointer-events: none;
          background: linear-gradient(to bottom, rgba(var(--tl-bg-rgb),.92) 0%, rgba(var(--tl-bg-rgb),.6) 55%, rgba(var(--tl-bg-rgb),0) 100%);
        }
        ytd-app[fullscreen]::before, ytd-watch-flexy[fullscreen] ~ *::before { display: none; }

        /* -- cor e tipografia (fonte do sistema, tracking por tamanho) -- */
        html { --ytd-rich-grid-item-margin: 24px !important; --yt-spec-base-background: var(--tl-bg) !important;
               --yt-spec-general-background-a: var(--tl-bg) !important; --yt-spec-call-to-action: #0a84ff !important; }
        html[dark] {
          --yt-spec-base-background: #000 !important;
          --yt-spec-raised-background: #0d0d0f !important;
          --yt-spec-menu-background: #1c1c1e !important;
          --yt-spec-general-background-a: #000 !important;
          --yt-spec-call-to-action: #0a84ff !important;
          --yt-spec-text-secondary: rgba(235,235,245,.6) !important;
          --yt-spec-10-percent-layer: rgba(255,255,255,.08) !important;
          --yt-spec-badge-chip-background: rgba(255,255,255,.08) !important;
          --ytd-rich-grid-item-margin: 24px !important;
        }
        html, body, ytd-app { background: var(--tl-bg) !important; }
        html, body, ytd-app, ytd-app *:not(svg):not(path) {
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif !important;
          -webkit-font-smoothing: antialiased;
        }

        /* títulos de vídeo: 15 semibold — a hierarquia vem do peso, não do tamanho */
        #video-title, .yt-lockup-metadata-view-model__title, .ytLockupMetadataViewModelTitle,
        h3.yt-lockup-metadata-view-model__heading-reset a, .ytLockupMetadataViewModelHeadingReset a {
          font-size: 15px !important; font-weight: 600 !important; line-height: 20px !important;
          letter-spacing: -.01em !important; color: var(--tl-title) !important;
        }
        /* metadados: 13 regular secundário */
        #metadata-line, #channel-name, ytd-channel-name, .yt-content-metadata-view-model,
        .ytContentMetadataViewModelHost, .ytContentMetadataViewModelMetadataRow,
        .yt-content-metadata-view-model__metadata-row, .ytContentMetadataViewModelMetadataText {
          font-size: 13px !important; line-height: 18px !important; color: var(--tl-secondary) !important;
        }
        /* títulos de secções/prateleiras: 22 bold, tracking negativo */
        #title-text #title, ytd-shelf-renderer #title, ytd-rich-shelf-renderer #title,
        ytd-reel-shelf-renderer #title, ytd-item-section-header-renderer #title,
        yt-section-header-view-model h2, .ytSectionHeaderViewModelTitle {
          font-size: 22px !important; font-weight: 700 !important; letter-spacing: -.02em !important; line-height: 28px !important;
        }
        /* título do vídeo aberto: 28 bold */
        #title h1, ytd-watch-metadata #title h1 yt-formatted-string {
          font-size: 28px !important; font-weight: 700 !important; letter-spacing: -.025em !important; line-height: 34px !important;
        }

        /* -- grelha: CSS Grid adaptável (sem buracos quando anúncios/Shorts são escondidos) -- */
        ytd-rich-grid-renderer > #contents {
          display: grid !important;
          grid-template-columns: repeat(auto-fill, minmax(300px, 1fr));
          column-gap: 24px; row-gap: 32px; align-items: start;
          padding: 16px 32px 40px !important; margin: 0 !important; max-width: 2400px;
        }
        ytd-rich-grid-renderer > #contents > ytd-rich-item-renderer {
          width: auto !important; margin: 0 !important; max-width: none !important; align-self: start;
        }
        ytd-rich-grid-renderer > #contents > ytd-rich-item-renderer > #content { margin: 0 !important; }
        ytd-rich-grid-renderer { --ytd-rich-grid-row-margin: 0px !important; }
        /* secções cujo conteúdo foi escondido não podem ocupar uma linha vazia na grelha */
        .tl-hide-shorts ytd-rich-section-renderer:has(grid-shelf-view-model),
        .tl-hide-shorts ytd-rich-section-renderer:has(ytm-shorts-lockup-view-model),
        .tl-hide-shorts ytd-rich-section-renderer:has(ytd-reel-shelf-renderer),
        ytd-rich-section-renderer:has(ytd-ad-slot-renderer),
        ytd-rich-section-renderer:has(ytd-statement-banner-renderer),
        ytd-rich-section-renderer:has(ytd-brand-video-shelf-renderer) { display: none !important; }
        ytd-rich-grid-renderer > #contents > ytd-rich-section-renderer,
        ytd-rich-grid-renderer > #contents > ytd-continuation-item-renderer,
        ytd-rich-grid-renderer > #contents > ytd-rich-grid-row { grid-column: 1 / -1; margin: 0 !important; }
        ytd-browse, ytd-search, ytd-watch-flexy { padding-left: 8px; padding-right: 8px; }

        /* -- miniaturas: raio 12, elevação suave ao passar o rato, resposta ao clique -- */
        ytd-thumbnail, ytd-thumbnail a#thumbnail, yt-thumbnail-view-model, .ytThumbnailViewModelHost,
        .yt-thumbnail-view-model, .ytThumbnailViewModelImage, ytd-playlist-thumbnail,
        a.yt-lockup-view-model__content-image, .ytLockupViewModelContentImage, ytd-thumbnail img, yt-image img {
          border-radius: 12px !important; overflow: hidden;
        }
        ytd-rich-item-renderer, ytd-compact-video-renderer, yt-lockup-view-model, ytd-video-renderer, ytd-grid-video-renderer {
          transition: transform .3s cubic-bezier(.25,.1,.25,1);   /* sem ressalto: o hover não tem momento */
          transform-origin: 50% 40%;
        }
        ytd-rich-item-renderer:hover, ytd-grid-video-renderer:hover { transform: scale(1.02); }
        ytd-compact-video-renderer:hover, ytd-video-renderer:hover,
        #secondary yt-lockup-view-model:hover { transform: scale(1.01); }
        ytd-rich-item-renderer:active, yt-lockup-view-model:active, ytd-video-renderer:active,
        ytd-compact-video-renderer:active { transform: scale(.98); transition-duration: .1s; }
        ytd-rich-item-renderer ytd-thumbnail, ytd-rich-item-renderer yt-thumbnail-view-model {
          transition: box-shadow .3s cubic-bezier(.25,.1,.25,1);
        }
        ytd-rich-item-renderer:hover ytd-thumbnail, ytd-rich-item-renderer:hover yt-thumbnail-view-model {
          box-shadow: 0 16px 40px rgba(0,0,0,.55), 0 0 0 .5px rgba(var(--tl-fg),.1);
        }
        ytd-thumbnail-overlay-time-status-renderer, .yt-badge-shape, badge-shape, .ytBadgeShapeHost {
          border-radius: 6px !important; backdrop-filter: blur(16px) saturate(180%);
          background: rgba(0,0,0,.5) !important; font-weight: 600 !important; font-size: 12px !important;
        }
        ytd-thumbnail-overlay-resume-playback-renderer #progress,
        .ytThumbnailOverlayProgressBarHostWatchedProgressBarSegment { background: #fff !important; }

        /* -- categorias: pílulas translúcidas, a selecionada em sólido -- */
        ytd-feed-filter-chip-bar-renderer, #chips-wrapper.ytd-feed-filter-chip-bar-renderer,
        #header.ytd-rich-grid-renderer, ytd-rich-grid-renderer #header {
          background: transparent !important;
        }
        ytd-feed-filter-chip-bar-renderer #chips-content { padding: 0 24px !important; }
        #right-arrow-button, #right-arrow { background: linear-gradient(to right, rgba(var(--tl-bg-rgb),0), var(--tl-bg) 45%) !important; }
        #left-arrow-button, #left-arrow { background: linear-gradient(to left, rgba(var(--tl-bg-rgb),0), var(--tl-bg) 45%) !important; }
        #right-arrow::before, #left-arrow::after, #right-arrow-button::before, #left-arrow-button::after {
          background: linear-gradient(to right, transparent, var(--tl-bg)) !important;
        }
        yt-chip-cloud-chip-renderer, .ytChipShapeChip, chip-shape .ytChipShapeButtonReset > div {
          border-radius: 999px !important; background: rgba(var(--tl-fg),.1) !important;
          border: .5px solid rgba(var(--tl-fg),.12) !important; font-weight: 500 !important; font-size: 13px !important;
          backdrop-filter: blur(20px) saturate(180%);
          transition: background .15s ease, transform .1s ease;
        }
        yt-chip-cloud-chip-renderer:hover, .ytChipShapeChip:hover { background: rgba(var(--tl-fg),.18) !important; }
        yt-chip-cloud-chip-renderer:active, .ytChipShapeChip:active { transform: scale(.96); }
        yt-chip-cloud-chip-renderer[selected], .ytChipShapeActive { background: var(--tl-sel-bg) !important; color: var(--tl-sel-fg) !important; }

        /* -- botões: cápsulas com resposta imediata ao clique -- */
        yt-button-shape button, .yt-spec-button-shape-next, .ytSpecButtonShapeNextHost, like-button-view-model button {
          border-radius: 999px !important; font-weight: 600 !important;
          transition: background .15s ease, transform .1s ease !important;
        }
        yt-button-shape button:active, .yt-spec-button-shape-next:active, .ytSpecButtonShapeNextHost:active { transform: scale(.96); }
        .yt-spec-button-shape-next--tonal, .ytSpecButtonShapeNextTonal {
          background: rgba(var(--tl-fg),.1) !important; backdrop-filter: blur(20px) saturate(180%);
        }
        .yt-spec-button-shape-next--tonal:hover, .ytSpecButtonShapeNextTonal:hover { background: rgba(var(--tl-fg),.18) !important; }

        /* -- leitor -- */
        /* só o contentor exterior é recortado (o .html5-video-container tem altura 0 e esconderia o vídeo) */
        ytd-watch-flexy:not([fullscreen]) #ytd-player { border-radius: 20px !important; overflow: hidden; }
        ytd-watch-flexy:not([fullscreen]) #player-container-inner { border-radius: 20px; box-shadow: 0 24px 64px rgba(0,0,0,.6); }
        .ytp-play-progress, .ytp-swatch-background-color, .ytp-scrubber-button { background: #fff !important; }
        ytd-watch-flexy #primary { padding-top: 8px; }
        ytd-watch-metadata { margin-top: 16px !important; }

        /* descrição: cartão discreto */
        #description.ytd-watch-metadata {
          border-radius: 12px !important; background: rgba(var(--tl-fg),.06) !important; padding: 4px 4px !important;
          transition: background .15s ease;
        }
        #description.ytd-watch-metadata:hover { background: rgba(var(--tl-fg),.1) !important; }

        /* cabeçalhos de canal sem caixa cinzenta */
        ytd-carousel-header-renderer, #page-header-container, yt-page-header-renderer, ytd-tabbed-page-header,
        #tabs-inner-container, tp-yt-app-header, #header.ytd-browse, ytd-c4-tabbed-header-renderer,
        #tabs-container.ytd-tabbed-page-header { background: transparent !important; }

        /* menus e diálogos: material espesso */
        tp-yt-iron-dropdown ytd-menu-popup-renderer, ytd-multi-page-menu-renderer, yt-sheet-view-model,
        tp-yt-paper-dialog {
          border-radius: 12px !important; background: var(--tl-menu) !important;
          backdrop-filter: blur(40px) saturate(180%); border: .5px solid rgba(var(--tl-fg),.12);
          box-shadow: 0 24px 64px rgba(0,0,0,.5) !important;
        }

        /* foco visível para teclado */
        a:focus-visible, button:focus-visible, [tabindex]:focus-visible {
          outline: 3px solid rgba(10,132,255,.8) !important; outline-offset: 2px; border-radius: 8px;
        }

        /* poupança de RAM/GPU: sem brilho ambiente (redesenha o vídeo num canvas)
           e sem pré-visualizações ao passar o rato (cada uma abre um segundo leitor) */
        #cinematics, #cinematics-container, #cinematic-container, .ytd-watch-flexy #cinematics,
        ytd-video-preview, #video-preview, #inline-preview-player, ytd-moving-thumbnail-renderer
        { display: none !important; }

        /* lixo extra */
        #secondary ytd-feed-nudge-renderer, ytd-ticket-shelf-renderer, ytd-info-panel-container-renderer,
        ytd-clarification-renderer, #ticket-shelf, ytd-brand-video-singleton-renderer,
        ytd-brand-video-shelf-renderer { display: none !important; }

        ::-webkit-scrollbar { width: 11px; background: transparent; }
        ::-webkit-scrollbar-thumb { background: rgba(var(--tl-fg),.2); border-radius: 10px;
          border: 3px solid transparent; background-clip: content-box; }

        /* -- acessibilidade -- */
        @media (prefers-reduced-motion: reduce) {
          ytd-rich-item-renderer, yt-lockup-view-model, ytd-video-renderer, ytd-compact-video-renderer,
          yt-chip-cloud-chip-renderer, .ytChipShapeChip, yt-button-shape button {
            transition: none !important; transform: none !important;
          }
        }
        @media (prefers-reduced-transparency: reduce) {
          ytd-app::before { background: var(--tl-bg); height: 60px; }
          yt-chip-cloud-chip-renderer, .ytChipShapeChip, .yt-spec-button-shape-next--tonal,
          tp-yt-iron-dropdown ytd-menu-popup-renderer, ytd-multi-page-menu-renderer {
            backdrop-filter: none !important; background: var(--tl-solid) !important;
          }
        }

        /* --- anúncios --- */
        ytd-ad-slot-renderer, ytd-in-feed-ad-layout-renderer, ytd-banner-promo-renderer,
        ytd-promoted-sparkles-web-renderer, ytd-display-ad-renderer, ytd-statement-banner-renderer,
        ytd-player-legacy-desktop-watch-ads-renderer, ytd-companion-slot-renderer,
        ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-ads"],
        #player-ads, #masthead-ad, ytd-merch-shelf-renderer, .ytp-ad-overlay-container,
        .ytp-ad-message-container, ytd-rich-item-renderer:has(ytd-ad-slot-renderer),
        ytd-rich-section-renderer:has(ytd-statement-banner-renderer),
        tp-yt-paper-dialog:has(ytd-enforcement-message-view-model),
        ytd-popup-container:has(ytd-mealbar-promo-renderer), ytd-mealbar-promo-renderer
        { display: none !important; }

        /* --- filtros opcionais (barra lateral da app) --- */
        .tl-hide-shorts ytd-reel-shelf-renderer,
        .tl-hide-shorts ytd-rich-shelf-renderer[is-shorts],
        .tl-hide-shorts ytd-rich-section-renderer:has(ytd-rich-shelf-renderer[is-shorts]),
        .tl-hide-shorts ytd-rich-section-renderer:has(ytm-shorts-lockup-view-model),
        .tl-hide-shorts grid-shelf-view-model,
        .tl-hide-shorts ytd-video-renderer:has(a[href^="/shorts/"]),
        .tl-hide-shorts ytd-rich-item-renderer:has(a[href^="/shorts/"]),
        .tl-hide-shorts yt-tab-shape[tab-title="Shorts"],
        .tl-hide-comments ytd-comments#comments,
        .tl-hide-related #secondary #related
        { display: none !important; }
      `;

      const addCSS = () => {
        if (document.getElementById('tubelimpo-css')) return;
        const s = document.createElement('style');
        s.id = 'tubelimpo-css';
        s.textContent = CSS;
        (document.head || document.documentElement).appendChild(s);
      };
      addCSS();

      let wasAd = false;
      const tick = () => {
        addCSS();
        const player = document.querySelector('#movie_player, .html5-video-player');
        const video = document.querySelector('video.html5-main-video');
        const isAd = !!(player && player.classList.contains('ad-showing'));
        if (isAd && video) {
          video.muted = true;
          if (isFinite(video.duration) && video.duration > 0) video.currentTime = video.duration;
          if (!wasAd) post(1);
        }
        if (wasAd && !isAd && video) { video.muted = false; video.playbackRate = 1; }
        wasAd = isAd;
        document.querySelectorAll('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, button[id^="skip-button"]')
          .forEach(b => b.click());
        const enf = document.querySelector('ytd-enforcement-message-view-model');
        if (enf) {
          enf.closest('tp-yt-paper-dialog')?.remove();
          document.querySelector('tp-yt-iron-overlay-backdrop')?.remove();
          if (video && video.paused) video.play().catch(() => {});
        }
      };

      // Leve: em vez de observar a página inteira, só observa a classe do leitor
      // (é aí que aparece "ad-showing") e faz uma verificação periódica barata.
      const start = () => {
        let observed = null;
        setInterval(() => {
          tick();
          const p = document.querySelector('#movie_player');
          if (p && p !== observed) {
            observed = p;
            new MutationObserver(tick).observe(p, { attributes: true, attributeFilter: ['class'] });
          }
        }, 600);
      };
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
      else start();
    })();
    """#
}
