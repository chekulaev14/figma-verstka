#!/bin/bash
# Инварианты процесса (гоняется на каждом стыке; в автономном режиме — частью green-package).
# Использование: invariant-check.sh <verstka/проект>
# Проверяет: биекция тег<->approval, отчёты-файлы, frozen не менялся после чекпоинта,
# просроченные OBLIGATIONS, «мягкие слова» в аудит-отчётах.
set -uo pipefail
GIT=/usr/bin/git
PROJ="$(/bin/realpath "${1:?verstka/<проект>}")"
REPO=$($GIT -C "$PROJ" rev-parse --show-toplevel); PNAME=$(basename "$PROJ")
FAIL=0
bad(){ echo "FAIL: $1"; FAIL=1; }
ok(){ echo "OK: $1"; }

# 1. Биекция: каждый тег checkpoint/<проект>/* имеет approval с used_by_tag == тег и sha == target
for TAG in $($GIT -C "$REPO" tag -l "checkpoint/$PNAME/*"); do
  NUM=$(echo "$TAG" | sed -E 's|.*/([0-9]+)-.*|\1|')
  AP="$REPO/.claude/approvals/$PNAME/checkpoint-$NUM.json"
  if [ ! -f "$AP" ]; then bad "тег $TAG без approval-файла"; continue; fi
  USED=$(python3 -c "import json;print(json.load(open('$AP')).get('used_by_tag') or '')")
  APSHA=$(python3 -c "import json;print(json.load(open('$AP'))['sha'])")
  TSHA=$($GIT -C "$REPO" rev-parse "$TAG^{commit}")
  [ "$USED" = "$TAG" ] || bad "approval checkpoint-$NUM не помечен тегом ($USED)"
  [ "$APSHA" = "$TSHA" ] || bad "тег $TAG указывает на $TSHA, approval на $APSHA"
done
[ $FAIL -eq 0 ] && ok "биекция тег<->approval"

# 2. Отчёты стыков существуют для каждого тега
for TAG in $($GIT -C "$REPO" tag -l "checkpoint/$PNAME/*"); do
  NUM=$(echo "$TAG" | sed -E 's|.*/([0-9]+)-.*|\1|')
  ls "$PROJ/artifacts/reports/checkpoint-$NUM"*.md >/dev/null 2>&1 || bad "нет отчёта checkpoint-$NUM.md для тега $TAG"
done

# 3. Frozen-файлы не менялись после последнего чекпоинта (кроме коммитов с 'frozen' в сообщении — поднятие версии слоя)
LASTTAG=$($GIT -C "$REPO" tag -l "checkpoint/$PNAME/*" | sort -t/ -k3 -V | tail -1)
if [ -n "$LASTTAG" ]; then
  CH=$($GIT -C "$REPO" log "$LASTTAG"..HEAD --oneline --invert-grep --grep=frozen -- \
    "${PROJ#$REPO/}/css/base.css" "${PROJ#$REPO/}/css/shared.css" "${PROJ#$REPO/}/partials" "${PROJ#$REPO/}/js/shared.js" | head -3)
  [ -n "$CH" ] && bad "frozen-слой менялся после $LASTTAG без пометки frozen: $CH" || ok "frozen нетронут после $LASTTAG"
fi

# 4. OBLIGATIONS: просроченные blocking
OBL="$PROJ/OBLIGATIONS.md"
if [ -f "$OBL" ]; then
  OPEN=$(grep -cE "\|\s*(open|просрочен)" "$OBL" 2>/dev/null || echo 0)
  BLOCK=$(grep -iE "blocking.*(open|просрочен)|просрочен.*blocking" "$OBL" | head -3)
  [ -n "$BLOCK" ] && bad "просроченные blocking-обязательства: $BLOCK" || ok "OBLIGATIONS: без просроченных blocking (open: $OPEN)"
fi

# 5. Мягкие слова в свежих аудит-отчётах (рационализация вместо факта)
SOFT=$(grep -lE "почти совпада|визуально норм|не критичн|скорее всего ок|допустимо на глаз|probably|minor issue" \
  "$PROJ/artifacts/reports"/audit-*.json 2>/dev/null | head -3)
[ -n "$SOFT" ] && bad "мягкие формулировки в аудит-отчётах (uncertainty = FAIL, не 'почти'): $SOFT" || ok "аудит-отчёты без мягких слов"

if [ $FAIL -eq 1 ]; then echo "ИНВАРИАНТ: FAIL"; exit 1; else echo "ИНВАРИАНТ: PASS"; fi
