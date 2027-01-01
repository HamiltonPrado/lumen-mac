# Notas das versões

Para lançar uma versão:

1. Escrever `release-notes/vX.Y.md` (ex.: `v3.8.md`) com o formato abaixo e fazer commit.
2. Criar e enviar a tag: `git tag v3.8 && git push origin v3.8`.

O GitHub (`.github/workflows/release.yml`) corre os testes, compila o `Lumen-3.8.dmg` universal com essa versão,
deixa a versão em rascunho com estas notas.

3. Assinar e publicar: `./tools/publish-release.sh v3.8`. A chave está no Porta-chaves do Mac de quem publica
   (`tools/sign-update.swift`); sem a assinatura, o Lumen não oferece a atualização.

Depois, dentro de uma hora, o tap do Homebrew (`HamiltonPrado/homebrew-lumen`)
atualiza-se sozinho. Sem ficheiro de notas, o GitHub gera-as a partir dos commits.

## Formato

A página Novidades do site (`docs/novidades.html`) lê a secção "Novidades" e separa as línguas por ` · `:

```markdown
## Novidades · What's new

- **Título em português** · texto em português. · **Title in English**: English text.

## Instalar · Install

…
```
