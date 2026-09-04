#!/usr/bin/env bash
# lib/rigs.sh и lib/rigs.lua обязаны читать rigs.conf одинаково.
#
# Реализаций две намеренно: rigdo срабатывает на каждое нажатие контрактной
# комбы, и поднимать lua ради одной строки конфига — заметная задержка. Цена
# этого решения — риск, что реализации разойдутся, и ловит его этот тест.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

failed=0

names_sh="$(rigs_names | tr '\n' ' ')"
names_lua="$(cd "$REPO/lib" && lua -e '
local rigs = require("rigs")
local out = {}
for _, r in ipairs(rigs.list()) do out[#out+1] = r.name end
io.write(table.concat(out, " "), " ")')"

if [[ "$names_sh" == "$names_lua" ]]; then
    echo "  ok   список ригов совпадает: $names_sh"
else
    echo "  FAIL списки разошлись"
    echo "       bash: $names_sh"
    echo "       lua:  $names_lua"
    failed=1
fi

while read -r name; do
    p_sh="$(rigs_path "$name")"
    # Имя идёт переменной окружения: позиционный аргумент lua принял бы за имя
    # скрипта, даже когда чанк задан через -e.
    p_lua="$(cd "$REPO/lib" && RIGS_NAME="$name" lua -e \
        'io.write(require("rigs").path(os.getenv("RIGS_NAME")))')"
    if [[ "$p_sh" == "$p_lua" ]]; then
        echo "  ok   $name: путь совпадает"
    else
        echo "  FAIL $name: bash='$p_sh' lua='$p_lua'"
        failed=1
    fi

    if [[ -d "$p_sh" ]]; then
        echo "  ok   $name: каталог существует"
    else
        echo "  FAIL $name: каталога нет — '$p_sh'"
        failed=1
    fi
done < <(rigs_names)

# Незаявленный риг — ненулевой код, а не пустая строка с нулём.
if rigs_path no-such-rig >/dev/null 2>&1; then
    echo "  FAIL незаявленный риг обязан давать ненулевой код"
    failed=1
else
    echo "  ok   незаявленный риг даёт ненулевой код"
fi

exit $failed
