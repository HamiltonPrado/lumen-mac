#!/bin/zsh
# Volta a buscar as respostas do YouTube usadas nos testes (sem sessão: nada pessoal).
# Usar quando o YouTube muda o formato: ./Tests/update-fixtures.sh && ./test.sh
set -e
cd "$(dirname "$0")/.."
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
TMP=$(mktemp -d)
for p in "search|/results?search_query=synthwave" "channel|/@RickAstleyYT" "channelvideos|/@RickAstleyYT/videos" "watch|/watch?v=dQw4w9WgXcQ"; do
  curl -sf -A "$UA" -H 'Accept-Language: pt-PT,pt;q=0.9' -H 'Cookie: SOCS=CAI' "https://www.youtube.com${p#*|}" -o "$TMP/${p%%|*}.html"
done
python3 - "$TMP" Tests/TubeLimpoTests/Fixtures <<'PY'
import json, re, sys
src, out = sys.argv[1], sys.argv[2]
def initial(html, var='ytInitialData'):
    for m in (f'var {var} = ', f'window["{var}"] = ', f'{var} = '):
        i = html.find(m)
        if i >= 0: return html[i + len(m):html.find(';</script>', i)]
    raise SystemExit(f'sem {var}')
scrub = lambda s: re.sub(r'"visitorData":"[^"]*"', '"visitorData":""', s)   # identificador anónimo do visitante
for n in ('search', 'channel', 'channelvideos'):
    obj = json.loads(initial(open(f'{src}/{n}.html').read()))
    open(f'{out}/{n}.json', 'w').write(scrub(json.dumps(obj, ensure_ascii=False, separators=(',', ':'))))
h = open(f'{src}/watch.html').read()
ver = re.search(r'"INNERTUBE_CONTEXT_CLIENT_VERSION":"[^"]+"', h).group(0)
open(f'{out}/watch.html', 'w').write(
    f'<html><script>ytcfg.set({{{ver}}});</script>'
    f'<script>var ytInitialPlayerResponse = {scrub(initial(h, "ytInitialPlayerResponse"))};</script>'
    f'<script>var ytInitialData = {scrub(initial(h))};</script></html>')
PY
rm -rf "$TMP"
ls -la Tests/TubeLimpoTests/Fixtures
