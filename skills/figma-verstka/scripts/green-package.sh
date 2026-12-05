#!/bin/bash
# Собирает «зелёный пакет» для автономного режима и генерит approval-файл для checkpoint-tag.sh.
# LLM пишет только отчёты; решение «пройден ли стык» принимает ЭТОТ скрипт по фактам на диске.
# Использование: green-package.sh <verstka/проект> <checkpoint-N> <имя-тега> [страницы через запятую]
# Требует (иначе FAIL): свежий gate-runN.json PASS каждой страницы, свежие audit-A/audit-B PASS,
# invariant-check.sh PASS, AUDIT_CRITERIA.lock.json не менялся (hash == стартовый).
set -euo pipefail
GIT=/usr/bin/git
PROJ="$(/bin/realpath "${1:?verstka/<проект>}")"; N="${2:?номер чекпоинта}"; NAME="${3:?имя тега}"
PAGES="${4:-}"
REPO=$($GIT -C "$PROJ" rev-parse --show-toplevel)
PNAME=$(basename "$PROJ")
FAIL=0; REASONS=()
bad(){ REASONS+=("$1"); FAIL=1; }

# 1. lock-критерии не менялись
LOCK="$PROJ/AUDIT_CRITERIA.lock.json"
if [ ! -f "$LOCK" ]; then bad "нет $LOCK (замораживается на СТАРТЕ)"; else
  CUR=$(md5 -q "$LOCK")
  START=$(python3 -c "import json;print(json.load(open('$LOCK')).get('criteria_hash_self',''))" 2>/dev/null || echo "")
  # criteria_hash_self пишется на старте = md5 файла без этого поля; проще: сверка с git — файл не менялся после старта
  CHANGED=$($GIT -C "$REPO" log --oneline --follow -- "${LOCK#$REPO/}" | wc -l | tr -d ' ')
  [ "$CHANGED" -gt 1 ] && bad "AUDIT_CRITERIA.lock.json менялся после старта ($CHANGED коммитов) — emergency stop"
fi

# 2. per-page гейты: последний gate-runN.json каждой страницы = PASS
if [ -n "$PAGES" ]; then
  for p in ${PAGES//,/ }; do
    LAST=$(ls -t "$PROJ/artifacts/reports/$p"/gate-*.json 2>/dev/null | head -1)
    if [ -z "$LAST" ]; then bad "нет gate-run у страницы $p"; continue; fi
    V=$(python3 -c "import json;print(json.load(open('$LAST'))['verdict'])")
    [ "$V" = "PASS" ] || bad "гейт $p: $V ($LAST)"
  done
fi

# 3. assets-check
"$(dirname "$0")/assets-check.sh" "$PROJ" >/dev/null 2>&1 || bad "assets-check.sh FAIL"

# 4. два независимых аудита: последние audit-*-A.json и audit-*-B.json = PASS, hash отчётов
AH=""; BH=""
for AUD in A B; do
  LASTA=$(ls -t "$PROJ/artifacts/reports"/audit-*-"$AUD".json 2>/dev/null | head -1)
  if [ -z "$LASTA" ]; then bad "нет отчёта аудитора $AUD (audit-roundN-$AUD.json)"; continue; fi
  R=$(python3 -c "import json;print(json.load(open('$LASTA'))['result'])" 2>/dev/null || echo BROKEN)
  [ "$R" = "PASS" ] || bad "аудитор $AUD: $R ($LASTA)"
  U=$(python3 -c "import json;print(len(json.load(open('$LASTA')).get('unresolved_deviations',[])))" 2>/dev/null || echo 1)
  [ "$U" = "0" ] || bad "аудитор $AUD: unresolved_deviations=$U"
  H=$(md5 -q "$LASTA"); [ "$AUD" = A ] && AH=$H || BH=$H
done

# 5. инвариант
"$(dirname "$0")/invariant-check.sh" "$PROJ" >/dev/null 2>&1 || bad "invariant-check.sh FAIL"

SHA=$($GIT -C "$REPO" rev-parse HEAD)
[ -z "$($GIT -C "$REPO" status --porcelain -- "${PROJ#$REPO/}")" ] || bad "рабочее дерево проекта грязное"

if [ $FAIL -eq 1 ]; then
  echo "GREEN-PACKAGE: FAIL"
  printf ' - %s\n' "${REASONS[@]}"
  "$(dirname "$0")/log-event.sh" "$PROJ" green-package gate.fail "стык $N: ${REASONS[*]:0:3}" >/dev/null 2>&1 || true
  exit 1
fi

AP_DIR="$REPO/.claude/approvals/$PNAME"; mkdir -p "$AP_DIR"
AP="$AP_DIR/checkpoint-$N.json"
[ -f "$AP" ] && { echo "GREEN-PACKAGE: FAIL — approval checkpoint-$N.json уже существует"; exit 1; }
python3 - "$AP" "$N" "$NAME" "$SHA" "$AH" "$BH" "$(md5 -q "$LOCK")" <<'EOF'
import json,sys,subprocess
p,n,name,sha,ah,bh,ch=sys.argv[1:]
ts=subprocess.run(['date','+%Y-%m-%dT%H:%M:%S'],capture_output=True,text=True).stdout.strip()
json.dump({"checkpoint":int(n),"name":name,"sha":sha,"source":"green-package",
 "quote":f"autonomous: green-package PASS (audit_A {ah}, audit_B {bh}, criteria {ch})",
 "audit_A_hash":ah,"audit_B_hash":bh,"criteria_hash":ch,"ts":ts,"used_by_tag":None},
 open(p,'w'),ensure_ascii=False,indent=2)
EOF
"$(dirname "$0")/log-event.sh" "$PROJ" green-package gate.pass "стык $N: пакет зелёный, approval создан" "$AP" >/dev/null 2>&1 || true
echo "GREEN-PACKAGE: PASS"
echo "approval создан: $AP (sha $SHA, audit_A $AH, audit_B $BH)"
echo "дальше: scripts/checkpoint-tag.sh $PNAME $REPO"
