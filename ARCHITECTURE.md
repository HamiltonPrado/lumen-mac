# Lumen — como o código está organizado

App nativa macOS (SwiftUI + WebKit) para ver YouTube sem anúncios. Target SwiftPM `TubeLimpo`,
macOS 26, Swift 6.2 em modo de linguagem 5. Identificador `local.tubelimpo.mac` (não mudar: perde-se a sessão).

## Compilar e instalar

```bash
./build-app.sh            # build.noindex/Lumen.app      — release, sem código de teste
./build-app.sh --tests    # build.noindex/LumenTests.app — debug, com LUMEN_TESTS
./build-app.sh --dmg      # também cria build.noindex/Lumen-<versão>.dmg (para as Releases do GitHub)
```

Instalar: fechar o Lumen, mover `/Applications/Lumen.app` para o Lixo e copiar `build.noindex/Lumen.app`.
`build.noindex` não é indexado pelo Spotlight (só a cópia em /Applications aparece).

## Pastas (`Sources/TubeLimpo/`)

| Pasta | O que tem |
|---|---|
| `App/` | Entrada (`App.swift`: menus, `Destination`, `MenuBarExtra` → `MenuBarPlayer`), janela (`ContentView.swift`: barra, pesquisa, WebView), `SettingsView`, `Theme` (claro/escuro/sistema), `Preferences` (chaves `Pref.*`) |
| `Browser/` | `Browser`, o modelo central (ver abaixo) |
| `Models/` | Estado observável por ecrã: `HomeModel`, `PageModel` + `NativePage`, `PlayerState`, `CommentsModel`, `PersonalLibrary` (histórico/gostos para a pesquisa), `ResumeStore` (continuar onde ficou), `VideoActionsModel` (gosto/subscrição do vídeo aberto), `ChannelBlocklist` (canais escondidos), `NewVideoNotifier` (avisos de vídeos novos), `LastSession` ("Continuar" ao reabrir), `HomeRecommender` (escolha do Início: 3 páginas, sem vistos, rotação do destaque, ≤2 por canal) |
| `YouTube/` | Falar com o YouTube: `HomeFeed` (HTML → `ytInitialData`, `Video`, browse com SAPISIDHASH), `WatchPageAPI` (página do vídeo, comentários, helpers `J`), `SearchSuggest` (sugestões, canais), `SearchFilter` (parâmetro `sp` da pesquisa), `AccountAPI` (gosto/subscrição/playlists com a sessão, via `HomeFeed.signedPOST`), `AdBlock` (regras de rede + scripts injetados) |
| `Views/Home` | Início estilo TV: destaque, categorias, filas, `VideoCard` |
| `Views/Pages` | Subscrições, Biblioteca, listas, pesquisa, canais |
| `Views/Watch` | Ecrã do vídeo (`LightWatchView`), controlos (`PlayerControls`), mini-leitor, comentários |
| `Views/Shared` | `ImageLoader` / `RemoteImage` (cache de 48 MB) |
| `Testing/` | `TestMode` (interruptor único) e `Browser+SelfTest` (só com `LUMEN_TESTS`) |

## O `Browser`

Um único `@MainActor final class Browser: ObservableObject`, dividido por ficheiros:

- `Browser.swift` — todo o estado (`@Published` e interno), `init` (configuração da WebView e scripts), `attach`, `releaseWebMemory`, helpers estáticos.
- `Browser+Navigation.swift` — `go`, `show(NativePage)`, `open(Video)`, `showHome`, canais, site completo, voltar/avançar, pesquisa, mini-leitor.
- `Browser+Player.swift` — comandos (`playerCommand` → postMessage para o iframe), seguinte/anterior, fila do Mix, `upNext`, cartão "A seguir", copiar link, PiP.
- `Browser+WatchLater.swift` — guardar/tirar de "Ver mais tarde".
- `Browser+Queue.swift` — a fila desta pessoa (`userQueue`: Tocar a seguir / Adicionar à fila), gosto e subscrição.
- `Browser+SponsorBlock.swift` — saltar partes marcadas (`YouTube/SponsorBlock.swift`: pedido privado por prefixo de hash).
- `Browser+AudioOnly.swift` — modo só áudio (tecla A; qualidade mínima + capa) e chat dos diretos (`isLiveNow`).
- `Browser+History.swift` — remover do histórico e pausar/retomar (tokens de "feedback" da página /feed/history).
- `Browser+Cast.swift` — Ver na TV: AirPlay (`webkitShowPlaybackTargetPicker` no frame do vídeo) e YouTube na TV
  (`YouTube/YouTubeTV.swift`: descoberta DIAL/SSDP, código de TV e sessão "lounge" — API não oficial).
- `Browser+Session.swift` — mantém a sessão viva (guarda os cookies devolvidos; abre o site escondido de 3 em 3 h) e `signIn()`.
- `Browser+Timer.swift` — temporizador para dormir e velocidade por canal.
- `Browser+Keyboard.swift` — atalhos (espaço, J/K/L, ←→, M, F, C, ⇧N/⇧P, Esc), gestos, eventos da janela.
- `Browser+WebKit.swift` — leitor leve (`loadLightPlayer`), delegados de navegação, mensagens `tubelimpo` vindas dos scripts.

As extensões não podem ter propriedades guardadas: estado novo vai para `Browser.swift`.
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
- Texto da interface em português de Portugal.

## Testes automáticos

Só na `LumenTests.app`. Correr o binário com variáveis de ambiente; a janela fica atrás de tudo e ignora o rato.
Sessão temporária, a não ser com `TL_TEST_PERSIST=1` (usa o login real). Nunca fechar o Lumen de /Applications.

```bash
TL_TEST_URL=watch:dQw4w9WgXcQ TL_TEST_PLAYER=1 TL_TEST_PERSIST=1 build.noindex/LumenTests.app/Contents/MacOS/Lumen
```

- `TL_TEST_URL`: `home`, `page:/feed/subscriptions`, `page:search:texto`, `watch:ID`, `light:ID` ou um URL.
- Cenários (valor `1` salvo indicação): `PLAYER`, `NAV`, `MIX`, `RELATED`, `END`, `FS`, `MINI`, `CC`, `COMMENTS`,
  `INFO`, `RESUME`, `CHIPS`, `CHIPSEL`, `FEED`, `MENUHIDE`, `SETTINGS`, `OPEN_FIRST`, `OPEN_LIVE`, `THEN_HOME`,
  `UIPROBE`, `NOH264`, `DESTS`, `PIP`, `QUEUE`, `SB` (SponsorBlock), `NEWSTUFF` (filtros, bloqueio, playlists, avisos em simulação), `AUDIO`, `APIPROBE=endpoint|json` (só leitura), `PAGEPROBE=/caminho`, `COMMENTPROBE`, `ROUND3` (histórico/comentários/Início/continuar, só leitura), `STORYBOARD` (miniaturas da barra), `HOVER=0…1` (simula o rato na barra de tempo), `WINSIZE=LxA` (muda o tamanho da janela), `CHPATH` (cartões com endereço do canal), `CAST` (AirPlay), `DIAL` (procura TVs e descreve cada aparelho DIAL, só leitura), `SAVEDTV` (TVs guardadas ainda acessíveis sem código), `HOMEPICK` (o que o Início escolheu), `CASTUI` (painel e capa, sem ligar a TVs), `FOCUS`/`FOCUSFLOW` (quem tem o teclado: atalhos do leitor), `ACCOUNT` (só lê, não mexe na conta), `ACCOUNTPROBE=ID`, `WL=ID` (guarda e tira de Ver mais tarde; não mexe se já lá estava), `BUG=A|B|C`, `LIB=q1,q2`, `SUGGEST=q`, `APPEARANCE=light|dark`, `JS=código`.
- Isolar problemas: `NOPAGE=1`, `NOCLEAN=1`, `NORULES=1` (desligam cada parte do bloqueio), `UA=…` (outra identidade).
- Capturas: `TL_TEST_WINSHOT=ficheiro.png` (+ `TL_TEST_WINSHOT_AT=n`, passo de 2,5 s), `TL_TEST_SHOT` (só a WebView).
- Para acrescentar um cenário: um bloco novo em `runSelfTest()` (`Testing/Browser+SelfTest.swift`).
  Fora de `Testing/`, usar só `TestMode.isOn / flag / value / log`.
