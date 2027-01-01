<p align="center">
  <img src="docs/icon.png" width="128" alt="Ícone do Lumen">
</p>

<h1 align="center">Lumen</h1>

<p align="center">
  Uma app nativa de YouTube para macOS: leve, sem anúncios e com o aspeto de uma app da Apple.
</p>

<p align="center">
  macOS 26 · SwiftUI + WebKit · Swift 6.2 · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/HamiltonPrado/lumen-mac/actions/workflows/build.yml"><img src="https://github.com/HamiltonPrado/lumen-mac/actions/workflows/build.yml/badge.svg" alt="Compilar"></a>
  <a href="https://github.com/HamiltonPrado/lumen-mac/releases/latest"><img src="https://img.shields.io/github/v/release/HamiltonPrado/lumen-mac?label=vers%C3%A3o" alt="Última versão"></a>
</p>

---

O Lumen junta ecrãs nativos (Início, Subscrições, Biblioteca, pesquisa, canais) a um leitor leve que mostra só o vídeo, com controlos próprios em Liquid Glass. A página completa do YouTube só abre quando é mesmo precisa. Por isso a app gasta bastante menos memória do que o site num navegador. A app segue a língua do Mac (português, inglês, espanhol ou francês).

<p align="center">
  <img src="docs/video.jpg" width="800" alt="Ecrã do vídeo: leitor com os controlos, a cor do vídeo no fundo e a coluna A seguir">
</p>

<p align="center">
  <img src="docs/pesquisa.jpg" width="395" alt="Pesquisa com filtros e canais">
  <img src="docs/canal.jpg" width="395" alt="Página nativa de um canal">
</p>

<p align="center">
  <img src="docs/perfis.jpg" width="800" alt="Ecrã Quem está a ver?, com um perfil por conta do YouTube">
</p>

> O Lumen é um projeto pessoal e não tem ligação ao YouTube nem à Google. Usa a tua conta através do próprio site e de partes internas do YouTube que não são oficiais e podem mudar.

## O que faz

**Ver**
- Início estilo app de TV: destaque grande, categorias e filas (Continuar a ver, Para ti, Subscrições, Ver mais tarde), que podes esconder e reordenar; recomendações variadas, sem o que já viste
- Leitor leve com controlos nativos: capítulos com miniaturas, legendas, velocidade (lembrada por canal), qualidade, repetir, temporizador para dormir e pré-visualização ao passar o rato pela barra de tempo
- Mini-leitor que continua a tocar enquanto navegas, imagem em imagem e ecrã inteiro
- Continua onde paraste, incluindo os vídeos vistos noutros aparelhos; as músicas começam do início
- "Continuar a ver" ao reabrir a app, se a fechaste a meio de um vídeo
- Modo só áudio (tecla A), com imagem desligada e qualidade mínima, para música e podcasts
- Shorts num ecrã próprio, na vertical, a mudar com ↑ ↓

**Sem distrações**
- Anúncios bloqueados em todo o lado
- Salta patrocínios e pedidos de subscrição com o [SponsorBlock](https://sponsor.ajay.app), de forma privada
- "Sem interesse" e "Não mostrar este canal" (também avisam o YouTube)

**Organizar**
- Fila: "Tocar a seguir" e "Adicionar à fila" em qualquer vídeo (botão ⋮ ou clique direito); os Mix tocam pela ordem
- Páginas de playlist nativas: reproduzir tudo, baralhar, mudar a ordem e tirar vídeos
- Várias contas do YouTube, cada uma com a sua sessão, e o ecrã "Quem está a ver?" ao abrir, com a foto da conta Google
- Gostar, Subscrever, Ver mais tarde e "Guardar em playlist…", incluindo criar playlists
- Pesquisa com sugestões do teu histórico e filtros (tipo, data, duração); pesquisar no histórico
- Histórico: pesquisar, remover vídeos e pausar/retomar o histórico do YouTube

**Comunidade**
- Ler e escrever comentários e respostas
- Chat dos diretos ao lado do vídeo
- Avisos do macOS quando um canal que subscreves publica

**Ver na TV**
- AirPlay (Apple TV e Smart TVs com AirPlay)
- YouTube na TV: encontra as TVs na rede ou associa com o código da TV, e comanda a partir do Mac (tempo, volume, fila), mesmo com outra página aberta; o Mac acompanha o que se faz no comando da TV

**Mac**
- Tema claro, escuro ou automático
- Atalhos de teclado (⌘/ mostra todos) e setas para andar entre os vídeos
- Os teus vídeos no Spotlight e controlo opcional na barra de menus
- Em Baixo consumo: no máximo 720p, imagens mais leves e menos animação
- Avisa quando há versão nova e atualiza com um clique

## Instalar

**Mais fácil:** descarrega o `Lumen-<versão>.dmg` em [Releases](https://github.com/HamiltonPrado/lumen-mac/releases/latest), abre-o e arrasta o Lumen para Aplicações. Como a app não é assinada por um programador registado na Apple, na primeira vez o macOS bloqueia-a: vai a **Definições do Sistema → Privacidade e Segurança** e carrega em **Abrir na mesma**. O Lumen avisa quando houver uma versão nova.

**Com o Homebrew:**

```bash
brew install --cask hamiltonprado/lumen/lumen
```

Funciona em Macs com Apple Silicon e Intel (macOS 26 ou posterior).

**A partir do código:** precisa de macOS 26 e das Command Line Tools da Apple (`xcode-select --install`).

```bash
git clone https://github.com/HamiltonPrado/lumen-mac.git
```

```bash
cd lumen-mac && ./build-app.sh
```

A app fica em `build.noindex/Lumen.app`. Para a instalar, arrasta-a para Aplicações. Na primeira vez inicia sessão no YouTube dentro da app.

A app é assinada só localmente (ad-hoc). Se a copiares para outro Mac, abre-a com o botão direito → Abrir.

## Atalhos e Siri

Na app **Atalhos**, a ação **Abrir URL** com um link `lumen://` controla o Lumen (e o atalho pode ser dito à Siri ou ter uma tecla):

| Link | Faz |
|---|---|
| `lumen://search?q=lofi` | Pesquisa |
| `lumen://open/subscriptions` | Abre Subscrições (também `history`, `watch-later`, `liked`, `playlists`, `library`, `music`, `shorts`…) |
| `lumen://continue` | Continua o último vídeo onde ficou |
| `lumen://watch?url=https://youtu.be/…` | Abre um vídeo do YouTube (ou `?v=ID`) |

Os links só navegam: nenhum mexe na conta.

## Desenvolvimento

| Comando | O que faz |
|---|---|
| `./build-app.sh` | Compila a app normal, sem código de teste |
| `./build-app.sh --tests` | Compila a `LumenTests.app`, com os testes automáticos (`TL_TEST_*`) |
| `./build-app.sh --dmg` | Também cria o instalador `.dmg` para as Releases |
| `./test.sh` | Testa a leitura dos dados do YouTube com respostas reais guardadas |
| `git tag v3.8 && git push origin v3.8` | Lança a versão: o GitHub compila-a e, depois de assinada, atualiza o Homebrew ([como](release-notes/README.md)) |

A organização do código, as regras a ter em conta e a lista de testes estão em [ARCHITECTURE.md](ARCHITECTURE.md).

```
Sources/TubeLimpo/
├── App/        entrada, janela, definições, tema, barra de menus
├── Browser/    o modelo central, dividido por tema (navegação, leitor, fila, TV…)
├── Models/     estado de cada ecrã (Início, páginas, leitor, comentários…)
├── YouTube/    falar com o YouTube (feeds, conta, pesquisa, SponsorBlock, TV)
├── Views/      Início, páginas, ecrã do vídeo e peças partilhadas
└── Testing/    modo de teste (só nas compilações de teste)
```

## Privacidade

- A sessão do YouTube fica na app, como num navegador. O Lumen não tem servidores próprios.
- O SponsorBlock recebe só os primeiros 4 caracteres de um código do vídeo, por isso não sabe o que estás a ver.
- A letra das músicas vem do [LRCLIB](https://lrclib.net) e só depois de a ativares: recebe o nome da canção e do artista.
- O que vês para as sugestões da pesquisa e para "Continuar a ver" fica guardado só neste Mac.

## Licença

[MIT](LICENSE).
