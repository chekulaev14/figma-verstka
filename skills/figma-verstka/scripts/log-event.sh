#!/bin/bash
# Единый журнал прогона: одна строка = одно событие. Пишут И скрипты (сами), И агенты (по правилу).
# Использование: log-event.sh <verstka/проект> <actor> <event> <detail> [ref]
#   actor: координатор | агент-<page> | аудитор-A/B | gate | assets-check | green-package | tag | инвариант
#   event: run.start|run.done | gate.pass|gate.fail | audit.pass|audit.fail | fix.dispatch |
#          decision | deviation | obligation | escalation | blocked | tag.set | emergency.stop
#   ref:   файл / узел Figma / DECISIONS-номер / OBL-id — чтобы grep-ать по сущности
set -euo pipefail
PROJ="$(/bin/realpath "${1:?проект}")"; ACTOR="${2:?actor}"; EVENT="${3:?event}"; DETAIL="${4:?detail}"; REF="${5:-}"
mkdir -p "$PROJ/logs"
TS=$(TZ=Europe/Moscow date '+%Y-%m-%dT%H:%M:%S')
python3 - "$PROJ/logs/run.jsonl" "$TS" "$ACTOR" "$EVENT" "$DETAIL" "$REF" <<'EOF'
import json,sys
p,ts,actor,event,detail,ref=sys.argv[1:]
rec={"ts":ts,"actor":actor,"event":event,"detail":detail}
if ref: rec["ref"]=ref
open(p,'a').write(json.dumps(rec,ensure_ascii=False)+"\n")
EOF
echo "[log] $TS $ACTOR $EVENT: $DETAIL"
