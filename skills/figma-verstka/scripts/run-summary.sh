#!/bin/bash
# Сводка прогона: хронология событий + все отступления/решения/отложенное в одном файле.
# Использование: run-summary.sh <verstka/проект>  → artifacts/reports/run-summary.md (+ stdout)
set -euo pipefail
PROJ="$(/bin/realpath "${1:?проект}")"
OUT="$PROJ/artifacts/reports/run-summary.md"; mkdir -p "$(dirname "$OUT")"
python3 - "$PROJ" > "$OUT" <<'EOF'
import json,os,sys,glob,re
proj=sys.argv[1]; name=os.path.basename(proj)
print(f"# Сводка прогона — {name}\n")

# 1. Хронология из run.jsonl
rl=os.path.join(proj,'logs','run.jsonl')
events=[]
if os.path.exists(rl):
    events=[json.loads(l) for l in open(rl) if l.strip()]
    print(f"## Хронология ({len(events)} событий)\n")
    for e in events:
        ref=f" [{e['ref']}]" if e.get('ref') else ""
        print(f"- {e['ts']} · **{e['actor']}** · {e['event']}: {e['detail']}{ref}")
    print()
    bad=[e for e in events if e['event'] in ('gate.fail','audit.fail','emergency.stop','blocked','deviation','escalation')]
    print(f"## Проблемные точки ({len(bad)})\n")
    for e in bad: print(f"- {e['ts']} · {e['actor']} · {e['event']}: {e['detail']}")
    print()
else:
    print("## Хронология\n\n(logs/run.jsonl отсутствует — журнал не вёлся, это само по себе нарушение)\n")

# 2. Отступления из DECISIONS.md
dec=os.path.join(proj,'DECISIONS.md')
if os.path.exists(dec):
    rows=[l for l in open(dec) if l.strip().startswith('|') and not re.match(r'\|\s*#',l) and '---' not in l]
    print(f"## Отступления и развилки — DECISIONS ({len(rows)})\n")
    for r in rows: print(r.rstrip())
    print()

# 3. Отложенное
obl=os.path.join(proj,'OBLIGATIONS.md')
if os.path.exists(obl):
    rows=[l for l in open(obl) if l.strip().startswith('|') and 'id' not in l.split('|')[1] and '---' not in l]
    op=[r for r in rows if 'open' in r or 'просрочен' in r]
    print(f"## Отложенные обязательства (всего {len(rows)}, открыто {len(op)})\n")
    for r in rows: print(r.rstrip())
    print()

# 4. Аудиты: вердикты + deviations
print("## Аудит-раунды\n")
for f in sorted(glob.glob(os.path.join(proj,'artifacts/reports','audit-*.json'))):
    try:
        d=json.load(open(f))
        devs=d.get('deviations',[]); un=d.get('unresolved_deviations',[])
        print(f"- {os.path.basename(f)}: **{d.get('result','?')}**, deviations={len(devs)}, unresolved={len(un)}")
        for dv in devs[:10]: print(f"  - {dv if isinstance(dv,str) else json.dumps(dv,ensure_ascii=False)[:200]}")
    except Exception: print(f"- {os.path.basename(f)}: (markdown/не-json)")
print()

# 5. Гейты по страницам: последний вердикт + число прогонов (красные раунды видны по количеству)
print("## Гейты страниц\n")
for pd in sorted(glob.glob(os.path.join(proj,'artifacts/reports','*'))):
    if not os.path.isdir(pd): continue
    runs=sorted(glob.glob(os.path.join(pd,'gate-*.json')))
    if not runs: continue
    last=json.load(open(runs[-1]))
    fails=sum(1 for r in runs if json.load(open(r))['verdict']=='FAIL')
    print(f"- {os.path.basename(pd)}: прогонов {len(runs)}, красных {fails}, финал **{last['verdict']}**")
EOF
cat "$OUT"
echo ""
echo "[сводка сохранена: $OUT]"
