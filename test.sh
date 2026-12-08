#!/bin/zsh
# Testes sem abrir a app: ./test.sh            → respostas guardadas do YouTube (Tests/TubeLimpoTests/Fixtures)
#                         LUMEN_LIVE=1 ./test.sh → também contra o YouTube verdadeiro (precisa de rede)
set -e
cd "$(dirname "$0")"
# só com as Command Line Tools: o plugin das macros de teste (@Test, #expect) não é encontrado sozinho
P=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
FLAGS=()
[ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && [ -f $P ] && FLAGS=(-Xswiftc -load-plugin-library -Xswiftc $P)
swift test $FLAGS "$@"
