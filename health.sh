#!/bin/zsh
# Saúde dos dados do YouTube: corre antes de cada versão.
# O YouTube muda os formatos sem avisar; isto lê o Início, uma pesquisa, um canal, as Subscrições
# e um vídeo (só leitura) e confirma que os dados têm o aspeto certo.
# Uso: ./health.sh   (sai com 1 se alguma verificação falhar)
cd "$(dirname "$0")"
[[ -x build.noindex/LumenTests.app/Contents/MacOS/Lumen ]] || ./build-app.sh --tests >/dev/null || exit 1
log=$(mktemp -t lumen-health)
env TL_TEST_PERSIST=1 TL_TEST_URL=home TL_TEST_HEALTH=1 build.noindex/LumenTests.app/Contents/MacOS/Lumen > "$log" 2>&1 &
pid=$!
for _ in {1..60}; do grep -q "^HEALTH RESULTADO" "$log" && break; sleep 1; done
kill $pid 2>/dev/null; sleep 1; kill -9 $pid 2>/dev/null
grep "^HEALTH" "$log"
grep -q "^HEALTH RESULTADO ok" "$log"; ok=$?
rm -f "$log"
[[ $ok -eq 0 ]] || { echo "Algo mudou no YouTube: vê as linhas com ✗ antes de lançar."; exit 1; }
