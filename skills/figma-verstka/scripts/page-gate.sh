#!/bin/bash
# Машинный per-page гейт изоляции (приёмка перед мержем; тот же скрипт для первого прогона и перепроверки).
# Использование: page-gate.sh <verstka/проект> <page> <разрешённые-брейкпоинты через запятую, напр. 900,760,600,390>
# Отчёт: artifacts/reports/<page>/gate-<runN>.json (номер прогона монотонный — повтор без нового файла невозможен).
set -uo pipefail
PROJ="$(/bin/realpath "${1:?проект}")"; PAGE="${2:?страница}"; BPS="${3:?список брейкпоинтов}"
CSS="$PROJ/css/$PAGE.css"; HTML=$(ls "$PROJ"/pages/*"$PAGE"*.html 2>/dev/null | head -1)
RDIR="$PROJ/artifacts/reports/$PAGE"; mkdir -p "$RDIR"
RUN=$(( $(ls "$RDIR"/gate-*.json 2>/dev/null | wc -l) + 1 ))
OUT="$RDIR/gate-$RUN.json"; FAIL=0; RES=()
add(){ RES+=("{\"check\":\"$1\",\"status\":\"$2\",\"detail\":\"$3\"}"); [ "$2" = "FAIL" ] && FAIL=1; }

[ -f "$CSS" ] || { echo "FAIL: нет $CSS"; exit 1; }

# 1. scope: все топ-селекторы начинаются с .page-<x> (кроме @media/@keyframes/:root запрещён)
LEAK=$(grep -nE "^[a-zA-Z#*:\[]|^\.[a-z]" "$CSS" | grep -v "^\s*[0-9]*:@" | grep -vE ":\s*\.page-$PAGE|^\s*[0-9]+:\.page-$PAGE" | head -5)
if [ -n "$LEAK" ]; then add scope FAIL "селекторы вне .page-$PAGE: $(echo $LEAK | head -c 200)"; else add scope OK "все селекторы под .page-$PAGE"; fi
grep -qn ":root" "$CSS" && add root-vars FAIL "новые :root-переменные в page-css запрещены" || add root-vars OK "нет"

# 2. raw-px брейкпоинты только из списка (правило про @media, ширины элементов из макета — норма)
BAD_BP=$(grep -oE "@media[^{]*\(\s*(max|min)-width:\s*[0-9]+px" "$CSS" | grep -oE "[0-9]+" | sort -u | while read n; do echo ",$BPS," | grep -q ",$n," || echo "$n"; done)
if [ -n "$BAD_BP" ]; then add breakpoints FAIL "@media вне списка [$BPS]: $BAD_BP"; else add breakpoints OK "@media только из списка"; fi

# 3. запреты в css/html
grep -qn "!important" "$CSS" && add important FAIL "!important в page-css" || add important OK "нет"
grep -qnE "^#|[^&]#[a-z-]+\s*\{" "$CSS" && add id-css FAIL "#id-селектор в css" || add id-css OK "нет"
if [ -n "$HTML" ]; then
  grep -qn "onclick=" "$HTML" && add inline-js FAIL "onclick= в html" || add inline-js OK "нет"
  grep -qnE "<script>[^<]" "$HTML" && add inline-script FAIL "инлайн <script> в html" || add inline-script OK "нет"
  grep -qnE 'src="https?://|href="https?://[^"]*\.(css|js)' "$HTML" && add hotlink FAIL "абсолютные url ассетов" || add hotlink OK "пути локальные"
fi
grep -qn "console\.log" "$PROJ/js/$PAGE.js" 2>/dev/null && add console WARN "console.log в page-js" || add console OK "нет"

# 4. deferred-обязательства: слова «потом/полиш/follow-up/TODO» в отчётах без id из OBLIGATIONS.md = FAIL
if ls "$RDIR"/report*.md >/dev/null 2>&1; then
  DEF=$(grep -hoiE "(потом|полиш|follow-up|todo)[^.]*" "$RDIR"/report*.md | grep -v "OBL-" | head -3)
  if [ -n "$DEF" ]; then add deferred FAIL "отложенное без id OBL-* из OBLIGATIONS.md: $(echo $DEF | head -c 150)"; else add deferred OK "все отложенные с id"; fi
fi

VERDICT=$([ $FAIL -eq 1 ] && echo FAIL || echo PASS)
printf '{"page":"%s","run":%s,"date":"%s","results":[%s],"verdict":"%s"}\n' \
  "$PAGE" "$RUN" "$(date '+%Y-%m-%dT%H:%M:%S')" "$(IFS=,; echo "${RES[*]}")" "$VERDICT" | tee "$OUT"
"$(dirname "$0")/log-event.sh" "$PROJ" gate "gate.$(echo $VERDICT | tr A-Z a-z | sed 's/pass/pass/;s/fail/fail/')" "страница $PAGE, прогон $RUN" "$OUT" >/dev/null || true
[ $FAIL -eq 1 ] && exit 1 || exit 0
