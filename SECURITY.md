# Segurança · Security

## Reportar uma falha · Reporting a vulnerability

**Não abras uma issue pública.** Usa o botão **Report a vulnerability** no separador
[Security](https://github.com/HamiltonPrado/lumen-mac/security/advisories/new) deste repositório.
O relatório fica privado até haver uma correção. Conta com uma resposta em poucos dias.

**Please don't open a public issue.** Use **Report a vulnerability** in this repository's
[Security](https://github.com/HamiltonPrado/lumen-mac/security/advisories/new) tab.
The report stays private until a fix is out. Expect a reply within a few days.

Diz, se puderes · If you can, include: a versão do Lumen · the Lumen version, o macOS · macOS version,
os passos para repetir · steps to reproduce, e o que acontece · and what happens.

## Versões com correções · Supported versions

Só a versão mais recente recebe correções; o Lumen avisa no Início quando há uma nova.
Only the latest version gets fixes; Lumen tells you on Home when there's a new one.

## Como o Lumen protege quem o usa · How Lumen protects you

- **Sem servidores.** A sessão do YouTube fica no teu Mac e só é enviada ao YouTube (e à Google, ao iniciar sessão).
  **No servers.** Your YouTube session stays on your Mac and is only sent to YouTube (and Google, when signing in).
- **Links das páginas** só abrem endereços web no navegador; uma página não consegue abrir ficheiros nem outras apps.
  **Links from pages** only open web addresses in your browser; a page can't open files or other apps.
- **Atualizações** só do repositório do Lumen, com o identificador, a versão e a assinatura verificados antes de trocar a app.
  **Updates** only come from Lumen's repository, with the identifier, version and signature checked before the app is replaced.
- **Runtime reforçado** do macOS: outros programas não podem injetar código no Lumen.
  macOS **hardened runtime**: other programs can't inject code into Lumen.
- **SponsorBlock** recebe só os primeiros 4 carateres do código do vídeo. · **SponsorBlock** only gets the first 4 characters of the video code.
- **Relatórios de crash** só saem se tu os publicares, e não levam nada da conta. · **Crash reports** only leave if you post them, and contain nothing from your account.

## Limitações conhecidas · Known limitations

O Lumen é assinado localmente (sem conta paga de programador Apple), por isso o macOS pede "Abrir na mesma" na
primeira vez. Descarrega-o só das [Releases](https://github.com/HamiltonPrado/lumen-mac/releases) ou com
`brew install --cask hamiltonprado/lumen/lumen` (o Homebrew confirma a impressão digital do ficheiro).

Lumen is signed locally (no paid Apple developer account), so macOS asks you to "Open Anyway" the first time.
Only download it from [Releases](https://github.com/HamiltonPrado/lumen-mac/releases) or with
`brew install --cask hamiltonprado/lumen/lumen` (Homebrew checks the file's fingerprint).

Chaves de segurança e passkeys não funcionam no login da Google dentro do Lumen (o macOS só as permite a apps
assinadas por um programador registado). Usa "Tentar de outra forma". · Security keys and passkeys don't work
for Google sign-in inside Lumen (macOS only allows them for apps signed by a registered developer). Use "Try another way".
