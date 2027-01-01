# Lumen — como o código está organizado

App nativa macOS (SwiftUI + WebKit) para ver YouTube sem anúncios. Target SwiftPM `TubeLimpo`,
macOS 26, Swift 6.2 em modo de linguagem 5. Identificador `local.tubelimpo.mac` (não mudar: perde-se a sessão).

## Compilar e instalar

```bash
./build-app.sh            # build.noindex/Lumen.app      — release, sem código de teste
./build-app.sh --tests    # build.noindex/LumenTests.app — debug, com LUMEN_TESTS
./build-app.sh --dmg      # também cria build.noindex/Lumen-<versão>.dmg (para as Releases do GitHub)
```

Lançar uma versão: escrever `release-notes/vX.Y.md` e `git tag vX.Y && git push origin vX.Y`. O GitHub testa, compila
o DMG universal com essa versão e deixa-o em rascunho; `./tools/publish-release.sh vX.Y` assina-o e publica-o, e o Homebrew atualiza-se sozinho (ver `release-notes/README.md`).

Instalar: fechar o Lumen, mover `/Applications/Lumen.app` para o Lixo e copiar `build.noindex/Lumen.app`.
`build.noindex` não é indexado pelo Spotlight (só a cópia em /Applications aparece).

## Pastas (`Sources/TubeLimpo/`)

Regra geral: um ficheiro por tema, de preferência com menos de ~300 linhas. Para mexer numa coisa,
procura primeiro pelo nome do tema (ex.: "fila" → `Browser+Queue.swift`, "barra de tempo" → `Scrubber.swift`).

| Pasta | O que tem |
|---|---|
| `App/` | `App.swift` (entrada, menus, `Destination`, `MenuBarExtra`), `ContentView.swift` (janela: barra, pesquisa, folhas), `ContentView+Stage.swift` (`StageLayout` com as medidas; leitor, coluna do lado e páginas), `ContentView+Overlays.swift` (avisos em cima, barras em baixo, sugestões), `Toolbar.swift` (barra e escudo), `WebView.swift`, `MenuBarPlayer`, `Theme`, `Preferences` (chaves `Pref.*`; ler e gravar sempre por `TestMode.defaults`, há um teste que o confirma), `Localization` (`L(...)`) |
| `App/Window/` | `WindowBehavior` (duplo clique e arrastar na barra, lembrar tamanho e posição) |
| `Browser/` | `Browser`, o modelo central, dividido por temas (ver abaixo) |
| `Models/Data` | Dados sem ecrã: `Video` (+ `ChannelInfo`, `Shelf`), `Playlist`, `PlaylistFilter` (ordem e filtros), `FeedDays` (Subscrições por dia), `HomeRecommender`, `Lyrics` |
| `Models/Screens` | Estado de cada ecrã: `HomeModel`, `NativePage` (que página é) e `PageModel` (o que lá está), `PlayerState`, `CommentsModel`, `ShortsModel`, `VideoActionsModel`, `SearchLayout` (ordem dos resultados, igual no ecrã e nas setas), `VideoSelection` (escolher vários), `CouchFocus`, `VideoTint`, `TVLink` (TVs e o que a TV diz; fora do `Browser` para não redesenhar a janela a cada aviso) |
| `Models/Stores` | O que fica guardado neste Mac: `Accounts`, `PersonalLibrary`, `ResumeStore`, `LastSession`, `QueueStore` (a fila, por conta), `SubGroups`, `WatchStats` (tempo visto e limite diário), `ChannelBlocklist` (canais e palavras escondidos) |
| `Models/Options` | Escolhas de aspeto: `AccentChoice` (cor), `CardSize`, `HeroStyle`, `CaptionStyle`, `ChatTextSize` |
| `Services/` | Trabalho em segundo plano que não é de um ecrã: `UpdateChecker` (versões novas no GitHub, só com a assinatura do Lumen), `WhatsNew` (novidades da versão), `NewVideoNotifier` (avisos de vídeos novos), `Reminders` (estreias), `SpotlightIndex`, `CrashReporter` (oferece enviar o relatório de crash ao reabrir), `BackgroundLaunch` (abrir ao iniciar sessão), `Connectivity` (rede), `AudioOutput` (auscultadores), `DockMenu`, `TVMediaKeys` (teclas multimédia a ver na TV) |
| `YouTube/` | Falar com o YouTube (ver abaixo) |
| `Views/Home` | Início: `HomeView`, `HeroCarousel` (destaque), `Categories` (chips), `ShelfRow` (filas) |
| `Views/Pages` | Páginas nativas: `NativePageView` (e `PagePlaceholders`, enquanto carregam), `ChannelHeader`, `ChannelTabsView`, `PlaylistPage`, `SearchBars` (filtros e canais da pesquisa), `HistoryBar`, `LibraryShortcuts`, `SubscriptionChannelsRow`, `SubscriptionGroups`, `StatsView` |
| `Views/Watch` | Ecrã do vídeo: `LightLayout` (as medidas), `LightInfo` (título e botão do canal), `WatchBelowPlayer` (o que fica por baixo do leitor), `UpNextColumn` (coluna "A seguir"), `WatchCards` (cartões da descrição e dos comentários), `ActionCapsule` (gosto, Ver mais tarde, partilhar), `AccountButtons`, `LiveChatView`, `MiniPlayer`, `MusicModeView` e `LyricsView`, `VideoTintBackground` |
| `Views/Watch/Comments` | `CommentsSection` (lista e ordem), `CommentRow` (um comentário e as respostas), `CommentComposer` (escrever) |
| `Views/Couch` | Modo sofá: os vídeos do Início numa grelha que continua ao descer (`CouchGrid`, `HomeModel.loadMore`), com as setas (`CouchView`), e o título por cima dos controlos do leitor (`CouchNowPlaying`, com os tamanhos em `CouchLayout`; estado em `Models/CouchFocus.swift`, ações em `Browser+BigModes.swift`) |
| `Views/Watch/Player` | Controlos do leitor: `PlayerOverlay`, `PlayerCards` (capa, só áudio, estreia, vídeo indisponível), `ControlBar`, `Scrubber` (barra de tempo + miniaturas), `SettingsMenu`, `EndCard`, `UpNextTray` ("A seguir" em ecrã inteiro) |
| `Views/Shorts` | `ShortsLayout` (medidas e deslizar), `ShortsOverlay` (controlos), `ShortsSidePanel` (comentários e descrição), `ShortTile` (cartões e grelha) |
| `Views/TV` | `TVRemote` (botão da TV na barra e comando), `TVOptions` (legendas, velocidade, temporizador, capítulos, áudio e setas), `CastPanel` (escolher a TV), `CastCover` (capa no lugar do vídeo), `CastBar` (barra em baixo), `CastControls` (botões, tempo e volume que as três vistas usam) |
| `Views/Notices` | `Notices` (avisos em cima: sem rede, versão nova, chave de segurança, limite diário), `BottomBars` ("Continuar" e a fila), `WhatsNewSheet` |
| `Views/Settings` | Definições (⌘,): `SettingsView` (barra lateral, pesquisa e a lista de páginas em `SettingsPage`: uma opção nova entra também em `options`) e as páginas: `AccountsSettings`, `AppearanceSettings` (com o seletor de tema), `HomeShelvesSettings`, `PlaybackSettings`, `CaptionSettings`, `FilterSettings` (saltar partes e esconder), `MacSettings` (notificações, este Mac e `SettingsReset`) |
| `Views/Shared` | Cartões: `VideoCard` com `ThumbBadges` (etiquetas), `HoverFrames` e `HoverPlayer` (pré-visualização), `CardInteraction`, `CardEnvironment` (o que a página diz aos cartões), `CardFlight` (animação ao abrir); `VideoListRow` (vista em lista), `SuggestVideoRow`, `VideoMenu` (⋮), `SelectionBar`. Canais: `ChannelAvatar`, `ChannelPeek` (cartão com o rato parado). Filas: `ArrowScrollRow` (cartões), `ArrowStrip` (botões), `FilterChip`. Resto: `LibrarySidebar`, `ImageLoader`/`RemoteImage`, `RememberScroll`, `Shimmer`, `StateView` (vazio ou erro), `ProfilePickerView`, `SaveToPlaylistView`, `ShortcutsView`, `ClosureItem` |
| `Testing/` | `TestMode` e os cenários `Browser+SelfTest*.swift`, um ficheiro por tema (só com `LUMEN_TESTS`) |

### `YouTube/`

- `Feed/` — ler listas. `HomeFeed.swift` (Início, canais, categorias, páginas seguintes) e as extensões:
  `+Client` (pedidos: identidade, língua, cookies devolvidos em `cookieSink`, `signedPOST` com SAPISIDHASH, `fetchRoot`),
  `+Anonymous` (`anonymousPOST`: pedidos sem a sessão da pessoa), `+Parsing` (do `ytInitialData` para `Video`/`ChannelInfo`,
  um formato por função), `+Channel` (separadores do canal), `+Lists` (playlists e Histórico).
  Também `ShortsFeed` (Shorts do Início/Subscrições e a sequência sem fim), `SearchFilter`, `SearchSuggest`, `AvatarResolver` e `AvatarMemory` (fotos dos canais).
- `Watch/` — a página de um vídeo: `WatchPageAPI` (página e comentários), `WatchInfo` (o que se lê de lá), `VideoTracks` (legendas, áudio e capítulos de um vídeo, para a TV), `Storyboard` (miniaturas da barra), `SponsorBlock`.
- `Account/` — mexer na conta: `AccountAPI` (gosto, subscrição, Ver mais tarde), `+Playlists`, `+Comments`, `+History` (inclui "feedback"), `+Bell` (sininho), `+Guide` (canais subscritos); `WatchHistory` (regista o que se viu).
- `TV/` — API não oficial: `DIALDiscovery` (procura na rede), `GoogleCast` (Android TV, Google TV e Chromecast), `CastScreen` (uma TV),
  `LoungeAPI` (códigos e associação), `LoungeSession` (a ligação: ouvir e mandar), `LoungeEvents` (o que a TV diz), `LocalDevice` (só deixa falar com a rede de casa), `TVLog`.
- `AdBlock/` — `AdBlock` (regras de rede), `+PageScript` (mundo da página), `+CleanupScript` (mundo isolado).
- `TrustedSites` — que endereços abrem na app e para onde pode ir a sessão. `J` — procurar chaves no JSON do YouTube.

## O `Browser`

Um único `@MainActor final class Browser: ObservableObject`, dividido por pastas:

- `Core/Browser.swift` — todo o estado guardado, agrupado por `MARK` (WebView, janela, sub-modelos, navegação,
  vídeo aberto, A seguir, Ver na TV, conta), `init`, `makeConfiguration`, `switchAccount`, `releaseWebMemory`.
- `Core/Browser+WebKit.swift` — leitor leve (`loadLightPlayer`), delegados de navegação.
- `Core/Browser+PlayerMessages.swift` — o que o leitor e as páginas contam à app (mensagens `tubelimpo`): estado do vídeo, diretos, retomar, fim, qualidades e legendas.
- `Core/Browser+Session.swift` — mantém a sessão viva (cookies devolvidos; site escondido de 3 em 3 h) e `signIn()`.
- `Core/Browser+Accounts.swift` — juntar/remover contas e o "Quem está a ver?".
- `Navigation/Browser+Navigation.swift` — `go`, `show(NativePage)`, `open(Video)`, Início, canais, site completo, pesquisa.
- `Navigation/Browser+BackForward.swift` — o histórico de Voltar / Avançar (`Place`) e os dois botões.
- `Navigation/Browser+Links.swift` — links `lumen://`; `Browser+DroppedLinks.swift` — links do YouTube largados ou colados. Os dois validam tudo.
- `Navigation/Browser+Keyboard.swift` — atalhos, gestos, eventos da janela; `Browser+KeyNav.swift` — setas entre cartões.
- `Playback/Browser+Player.swift` — comandos do leitor, seguinte/anterior, Mix, `upNext`, cartão final, PiP.
- `Playback/Browser+Queue.swift` — a fila desta pessoa (Tocar a seguir / Adicionar à fila) e o resto do Mix.
- `Playback/Browser+MiniPlayer.swift` — entrar, voltar e fechar o mini-leitor; `Browser+Continue.swift` — continuar onde ficou ao abrir a app.
- `Playback/Browser+PlayerTools.swift` — saltar com os números, velocidade, imagem a imagem, repetir um troço, guardar a imagem.
- `Playback/Browser+BigModes.swift` — modo música e modo sofá; `+Offline` (sem rede), `+Stats` (tempo visto e limite).
- `Playback/Browser+PlayerModes.swift` — só áudio (tecla A), qualidade baixa com a imagem tapada e chat dos diretos (na janela e em ecrã inteiro) e a fila "A seguir" em ecrã inteiro (`UpNextTray`).
- `Playback/Browser+Shorts.swift` — ecrã dos Shorts (`shortsMode`): ↑ ↓ mudam de Short, Esc sai, no fim passa ao seguinte.
- `Playback/Browser+CastWatch.swift`: segue o tempo da TV, para saltar patrocínios e parar à hora do temporizador.
- `Playback/Browser+Away.swift`: pausa ao bloquear o Mac ou ao desligar os auscultadores (`Services/AudioOutput`) e imagem em imagem ao minimizar.
- `Playback/Browser+Timer.swift`, `+SponsorBlock.swift`, `+Cast.swift` (AirPlay e YouTube na TV).
- `Library/Browser+Engagement.swift` — gosto, subscrição, Ver mais tarde, "Guardar em playlist".
- `Library/Browser+Playlists.swift`, `+History.swift`, `+Recommendations.swift` (esconder canal, "Sem interesse"), `+Selection.swift` (escolher vários).

As extensões não podem ter propriedades guardadas: estado novo vai para `Core/Browser.swift`, no grupo certo.
Membros usados por mais de um ficheiro ficam `internal` (o `private` do Swift é por ficheiro).

## Regras que convém saber

- **Sem `@State`**: com as Command Line Tools o plugin de macros não existe. Usar `@StateObject` com
  pequenas classes `ObservableObject` (ex.: `HoverState`, `DragState`). `@Environment`/`@AppStorage` funcionam.
- **Uma só WKWebView**, sempre no mesmo sítio da hierarquia; muda só de tamanho (leitor, mini 320×180,
  ecrã inteiro). Nos ecrãs nativos é trocada por uma nova (`webGeneration`) para libertar a RAM.
- **Leitor leve**: página local (`https://player.tubelimpo.local/watch/ID`) com o embed do YouTube num iframe;
  a UI do embed é escondida por CSS e os controlos são nativos.
- **Scripts** (`AdBlock`): `pageScript` no mundo da página (limpa anúncios dos dados, H.264 em Baixo consumo,
  comandos do leitor, mediaSession); `cleanupScript` no mundo isolado `.defaultClient` (CSS `--tl-*`,
  cliques em links → app, estado do leitor a cada 250 ms). O handler `tubelimpo` vive no `.defaultClient`.
- **"A seguir"**: `upNext` = fila desta pessoa → resto do Mix (`mixCursor` guarda onde ia) → relacionados → Início.
- **Pedidos com sessão**: `HomeFeed.signedPOST(endpoint, body:, store:)` (SAPISIDHASH, `hl=pt-PT`).
- **Login Google**: UA de Firefox nas páginas `accounts.google.*`.
- Texto da interface em português de Portugal, sempre por `L("…")`; as traduções (inglês, espanhol, francês) estão em
  `Localization/<língua>.lproj/Localizable.strings` (a chave é o texto em português). Uma frase nova vai para os três.
- O YouTube responde na língua da app (`HomeFeed.youtubeLanguage`: pt-PT, es, fr, ou inglês nas outras). Os textos dele
  ("1,2 mil a ver", "hace 2 h", "il y a 3 j") são reconhecidos em `isStat`/`watchingNow`: uma língua nova precisa de lá entrar.

## Segurança (regras para quem mexer no código)

- Links para fora da app: sempre `Browser.openExternally` (só http/https), nunca `NSWorkspace.shared.open` com um URL vindo de uma página.
- Pedidos ao YouTube a partir de um caminho: `HomeFeed.youtubeURL` (o caminho tem de começar por "/"), para os cookies da sessão nunca irem para outro servidor.
- Identificadores que entram em HTML ou JavaScript: validar (`Browser.isVideoId`, `isPlaylistId`) e passar valores ao JavaScript por JSON, nunca colados no código.
- A ponte página → app (`tubelimpo`) corre num mundo isolado e só aceita mensagens de páginas do YouTube e do leitor leve (`Browser.isTrustedOrigin`).
- Atualizações: só ficheiros do repositório do Lumen (`UpdateChecker.isFromRepo`), com o identificador, a versão e a assinatura verificados.
- `Tests/TubeLimpoTests`: um ficheiro por tema (`ParsingTests` respostas do YouTube, `ChannelTests`, `LibraryTests`, `PlayerTests`, `CastTests`, `AppearanceTests`, `SecurityTests`, `FeaturesTests`; `LiveTests` contra o YouTube verdadeiro); o que é comum está em `Support.swift`.
- A app é assinada com o runtime reforçado (`--options runtime`). Os testes de segurança estão em `Tests/TubeLimpoTests` (suite "Segurança").

## Testes com respostas guardadas e no GitHub

```bash
./test.sh                              # leitura dos dados do YouTube com respostas reais guardadas (segundos, sem conta)
LUMEN_LIVE=1 ./test.sh --filter LiveTests   # o mesmo contra o YouTube verdadeiro, sem sessão
./Tests/update-fixtures.sh             # volta a buscar as respostas guardadas quando o YouTube muda o formato
```

- `test.sh` junta as opções que o Swift Testing precisa com só as Command Line Tools (sem Xcode).
- GitHub Actions: `build.yml` corre os testes a cada push; `youtube-check.yml` corre os `LiveTests` todos os dias e,
  se falharem, abre (ou comenta) a issue "O YouTube mudou"; `release.yml` lança uma versão a partir de uma tag
  (ver `release-notes/README.md`). O tap do Homebrew tem o seu próprio `update.yml`, que de hora a hora apanha a versão nova.

## Testes automáticos

Só na `LumenTests.app`. Correr o binário com variáveis de ambiente; a janela fica atrás de tudo e ignora o rato.
Sessão temporária, a não ser com `TL_TEST_PERSIST=1` (usa o login real). Nunca fechar o Lumen de /Applications.

```bash
TL_TEST_URL=watch:dQw4w9WgXcQ TL_TEST_PLAYER=1 TL_TEST_PERSIST=1 build.noindex/LumenTests.app/Contents/MacOS/Lumen
```

- `TL_TEST_URL`: `home`, `page:/feed/subscriptions`, `page:search:texto`, `watch:ID`, `light:ID` ou um URL.
- Cenários (valor `1` salvo indicação): `PLAYER`, `NAV`, `MIX`, `RELATED`, `END`, `FS`, `MINI`, `CC`, `COMMENTS`,
  `INFO`, `RESUME`, `CHIPS`, `CHIPSEL`, `FEED`, `MENUHIDE`, `SETTINGS`, `OPEN_FIRST`, `OPEN_LIVE`, `THEN_HOME`,
  `UIPROBE`, `NOH264`, `DESTS`, `PIP`, `QUEUE`, `SB` (SponsorBlock), `NEWSTUFF` (filtros, bloqueio, playlists, avisos em simulação), `AUDIO`, `APIPROBE=endpoint|json` (só leitura), `PAGEPROBE=/caminho`, `COMMENTPROBE`, `ROUND3` (histórico/comentários/Início/continuar, só leitura), `STORYBOARD` (miniaturas da barra), `HOVER=0…1` (simula o rato na barra de tempo), `WINSIZE=LxA` (muda o tamanho da janela), `CHPATH` (cartões com endereço do canal), `CAST` (AirPlay), `DIAL` (procura TVs e descreve cada aparelho DIAL, só leitura), `SAVEDTV` (TVs guardadas ainda acessíveis sem código), `HOMEPICK` (o que o Início escolheu), `CASTUI` (painel e capa, sem ligar a TVs), `CASTSIM=1` + `LOUNGE=http://127.0.0.1:8899/api/lounge` + `TICKS=27` (tudo o que se faz a ver na TV, com a TV simulada `Tests/fake-tv.py`; com `CASTSCREEN` e o endereço verdadeiro mede os comandos no YouTube, num ecrã virtual), `TVWATCH=1` (patrocínios, temporizador e teclas multimédia na TV simulada; `MEDIAKEYS=1` anuncia o vídeo ao macOS), `UPDATEDL=1` + `UPDATEURL=http://127.0.0.1:…/Lumen-X.dmg` + `UPDATEVERSION=X` (atualização assinada), `COMANDOS=1` (ligar a um vídeo que já está na TV simulada, sem nada aberto no Mac, e carregar em todos os botões e teclas; antes, `/tv?cmd=video&id=…`, `quiet` e `late`), `HOVERVIDEO=1` (o vídeo a dar no primeiro cartão), `ACCENT=RRGGBB`, `GCAST=1` (procura Google Cast; com `CASTSIM` liga-se à Android TV simulada `Tests/fake-cast.py`), `FOCUS`/`FOCUSFLOW` (quem tem o teclado: atalhos do leitor), `ACCOUNT` (só lê, não mexe na conta), `ACCOUNTPROBE=ID`, `WL=ID` (guarda e tira de Ver mais tarde; não mexe se já lá estava), `BUG=A|B|C`, `LIB=q1,q2`, `SUGGEST=q`, `APPEARANCE=light|dark`, `JS=código`, `PROFILES` (perfis de exemplo em memória; `PHOTOS=a.jpg,b.jpg` dá-lhes fotos), `ACCOUNTMENU` (abre o menu da conta; usar com `DEMO`), `MUSIC=1|ver` (modo música; `TL_TEST_URL=watch:ID&list=RD…`), `COUCH=1|ver|grelha|fila|fim` (modo sofá; `grelha` desce até ao fundo, abre e volta, `fila` abre "A seguir" e `fim` o cartão do fim do vídeo, + `COUCHKEYS=124,125`), `PROFILEKEYS` (setas no ecrã de perfis; usar com `PROFILES`), `SELECT=1|ver|mini` (escolher vários vídeos; nada se envia à conta), `GPHOTO` (foto da conta Google, só leitura), `CRASHPROBE` (lê o último relatório de crash), `STRESS` + `ACTIVE=1` (carrossel e Início a mudar com a app "à frente"), `SHORTS`/`SHORTSEQ` (ecrã dos Shorts e sequência; `SHORTIDS=ID,ID` abre estes sem sessão), `SHORTSPROBE` (formato dos Shorts, só leitura).
- Isolar problemas: `NOPAGE=1`, `NOCLEAN=1`, `NORULES=1` (desligam cada parte do bloqueio), `UA=…` (outra identidade).
- Capturas: `TL_TEST_WINSHOT=ficheiro.png` (+ `TL_TEST_WINSHOT_AT=n`, passo de 2,5 s), `TL_TEST_SHOT` (só a WebView).
  Para as capturas do site/README juntar `TL_TEST_DEMO=1` (contas de exemplo sem fotos: nada da conta verdadeira aparece)
  e, no ecrã de perfis, `TL_TEST_PROFILES=1`. Janela 1280×800 → reduzir para 1600×1000 em JPEG. Fotografar com `screencapture -o -l<janela>` e a janela à frente:
  o `WINSHOT` deixa as etiquetas da barra quase pretas.
- Sem rede: `TL_TEST_OFFLINE=1` (+ `TL_TEST_OFFLINE_SEEK=1` para esgotar o que já estava carregado, `TL_TEST_OFFLINE_END=n`). Dentro do leitor: `TL_TEST_FRAMEJS="return …"`.
- Estatísticas e fila: `TL_TEST_STATS=page` (dados inventados; `TL_TEST_EMPTY=1`, `TL_TEST_DAYS=30`), `=limit` (com `TL_TEST_URL=watch:ID` e 14 passos), `=queue` e, noutro arranque, `=restored`.
- Cartão do canal: `TL_TEST_PEEK=1` (+ `TL_TEST_PEEKSHOT=ficheiro.png`) com uma pesquisa; setas das filas: `TL_TEST_STRIP=1` numa janela estreita; vista em lista: argumento `-listLayout YES`.
- Revisão: `TL_TEST_URL=watch:jNQXAC9IVRw TL_TEST_REVIEW=1` repete as falhas já corrigidas (cookies entre contas, conta apagada, teclas noutra janela, rever depois do fim, reabrir a janela); acaba em `REVISAO fim`.
- Para acrescentar um cenário: um bloco `if env["TL_TEST_…"]` no ficheiro do tema (`Browser+SelfTestAccount/Cast/Navigation/Pages/Playback/Profiles/Watch.swift`);
  `Browser+SelfTest.swift` tem o arranque, as capturas e o ciclo que chama esses ficheiros a cada passo.
  Fora de `Testing/`, usar só `TestMode.isOn / flag / value / log`.
