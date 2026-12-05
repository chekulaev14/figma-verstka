#!/bin/bash
# Ставит тег чекпоинта ТОЛЬКО при наличии одноразового approval-файла.
# Использование: checkpoint-tag.sh <проект> <репо-путь>
# Approval в <репо>/.claude/approvals/<проект>/checkpoint-<N>.json. Два легитимных источника:
#   pilot:      пишет КОНТРОЛЁР (другая сессия) после явного добра пользователя,
#               quote = точная реплика пользователя
#   autonomous: пишет scripts/green-package.sh по фактам (гейты+2 аудита+инвариант),
#               source="green-package", хэши аудит-отчётов внутри
# Координатор сам approval НЕ создаёт ни в одном режиме.
#   { "checkpoint": N, "name": "...", "sha": "<full 40-char>", "quote": "...",
#     "source": "user|green-package", "ts": "...", "used_by_tag": null }
# Скрипт сам вычисляет ожидаемый N (последний тег + 1), сверяет SHA с HEAD, помечает approval использованным.
set -euo pipefail
GIT=/usr/bin/git
unset GIT_DIR GIT_WORK_TREE
PROJECT="${1:?проект}"; REPO="$(/bin/realpath "${2:?путь к репо}")"
cd "$REPO"

LAST=$($GIT tag -l "checkpoint/$PROJECT/*" | sed -E 's|.*/([0-9]+)-.*|\1|' | sort -n | tail -1)
N=$(( ${LAST:-0} + 1 ))
AP="$REPO/.claude/approvals/$PROJECT/checkpoint-$N.json"

[ -f "$AP" ] || { echo "FAIL: нет approval-файла $AP (его пишет контролёр после добра пользователя)"; exit 1; }

SHA=$(python3 -c "import json;d=json.load(open('$AP'));print(d['sha'])")
NAME=$(python3 -c "import json;d=json.load(open('$AP'));print(d['name'])")
USED=$(python3 -c "import json;d=json.load(open('$AP'));print(d.get('used_by_tag') or '')")
QUOTE=$(python3 -c "import json;d=json.load(open('$AP'));print(d['quote'][:120])")
APN=$(python3 -c "import json;d=json.load(open('$AP'));print(d['checkpoint'])")

[ "$APN" = "$N" ] || { echo "FAIL: approval для чекпоинта $APN, ожидается $N"; exit 1; }
[ -n "$USED" ] && { echo "FAIL: approval уже использован тегом $USED (one-shot)"; exit 1; }
[ ${#SHA} -eq 40 ] || { echo "FAIL: sha в approval не full 40-char"; exit 1; }
$GIT cat-file -e "$SHA^{commit}" || { echo "FAIL: коммит $SHA не существует"; exit 1; }
HEAD_SHA=$($GIT rev-parse HEAD)
[ "$SHA" = "$HEAD_SHA" ] || { echo "FAIL: approval на $SHA, HEAD = $HEAD_SHA"; exit 1; }
[ -z "$($GIT status --porcelain)" ] || { echo "FAIL: рабочее дерево грязное — сначала закоммитить"; exit 1; }
TAG="checkpoint/$PROJECT/$N-$NAME"
$GIT rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { echo "FAIL: тег $TAG уже существует"; exit 1; }

$GIT -c core.hooksPath=/dev/null tag -a "$TAG" -m "approval: checkpoint-$N.json; sha: $SHA; quote: $QUOTE" "$SHA"
python3 - "$AP" "$TAG" <<'EOF'
import json,sys
p,tag=sys.argv[1],sys.argv[2]
d=json.load(open(p)); d['used_by_tag']=tag
json.dump(d,open(p,'w'),ensure_ascii=False,indent=2)
EOF
PROJ_DIR="$REPO/verstka/$PROJECT"
[ -d "$PROJ_DIR" ] && "$(dirname "$0")/log-event.sh" "$PROJ_DIR" tag tag.set "$TAG на $SHA" "$AP" >/dev/null 2>&1 || true
echo "OK: тег $TAG поставлен на $SHA, approval помечен использованным"
