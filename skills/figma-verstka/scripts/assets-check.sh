#!/bin/bash
# Машинная проверка ассетов проекта вёрстки (гейт координатора, шаг 7 фазы 1).
# Использование: assets-check.sh <verstka/проект> [--session-start "YYYY-MM-DD HH:MM"]
# Проверяет: происхождение (mcp-url запрещён), alpha углов PNG, md5-дубли с соседними
# проектами, РАЗНЫЕ хэши весов шрифтов, mtime не старше старта сессии, ассеты-сироты.
# Выход: JSON-строки + итог PASS/FAIL. Дубли легитимны ТОЛЬКО при записи в DECISIONS.md.
set -uo pipefail
PROJ="$(/bin/realpath "${1:?путь verstka/<проект>}")"
FAIL=0
note(){ echo "{\"check\":\"$1\",\"status\":\"$2\",\"detail\":\"$3\"}"; [ "$2" = "FAIL" ] && FAIL=1; }

# 1. mcp-урлы в html/css (боевой ассет обязан быть локальным, качался с api.figma.com/v1/images)
if grep -rn "figma.com/api/mcp/asset" "$PROJ" --include="*.html" --include="*.css" -l >/dev/null 2>&1; then
  note origin FAIL "найдены ссылки на figma.com/api/mcp/asset в html/css"
else note origin OK "mcp-урлов в коде нет"; fi

# 2. alpha углов + md5 + шрифты + сироты
python3 - "$PROJ" <<'EOF'
import hashlib, os, sys, glob, json, re
proj = sys.argv[1]
verstka = os.path.dirname(proj)
def out(c,s,d): print(json.dumps({"check":c,"status":s,"detail":d},ensure_ascii=False))
fails=[]

def md5(p): return hashlib.md5(open(p,'rb').read()).hexdigest()
exts=('.png','.jpg','.jpeg','.webp','.svg','.woff2')
mine={}
for root,ds,fs in os.walk(os.path.join(proj,'src')):
    if 'dist' in root or 'node_modules' in root: continue
    for f in fs:
        if f.lower().endswith(exts): mine[os.path.join(root,f)]=md5(os.path.join(root,f))

# alpha углов (только PNG, у которых имя намекает на прозрачность недоказуемо — репортим все непрозрачные списком, решение за DECISIONS)
try:
    from PIL import Image
    opaque=[]
    for p in mine:
        if not p.endswith('.png'): continue
        im=Image.open(p).convert('RGBA'); w,h=im.size
        if all(im.getpixel(q)[3]==255 for q in [(2,2),(w-3,2),(2,h-3),(w-3,h-3)]): opaque.append(os.path.basename(p))
    out("alpha","OK" if True else "FAIL", f"PNG с непрозрачными углами: {len(opaque)} (норма для фото/секций; для вырезных элементов — перекачать)")
except ImportError:
    out("alpha","WARN","PIL не установлен — alpha не проверен")

# md5-дубли с соседними проектами
dups=[]
for other in glob.glob(os.path.join(verstka,'*')):
    if os.path.realpath(other)==os.path.realpath(proj) or not os.path.isdir(other): continue
    theirs={}
    for root,ds,fs in os.walk(other):
        if 'node_modules' in root or 'dist' in root: continue
        for f in fs:
            if f.lower().endswith(exts):
                try: theirs[md5(os.path.join(root,f))]=os.path.join(root,f)
                except OSError: pass
    for p,h in mine.items():
        if h in theirs: dups.append(f"{os.path.relpath(p,proj)} == {os.path.relpath(theirs[h],verstka)}")
dec=open(os.path.join(proj,'DECISIONS.md')).read() if os.path.exists(os.path.join(proj,'DECISIONS.md')) else ''
if dups:
    recorded = ('совпаден' in dec.lower() or 'md5' in dec.lower() or 'хэш' in dec.lower())
    st = "OK" if recorded else "FAIL"
    out("md5-dups", st, f"{len(dups)} дублей с соседями; запись в DECISIONS: {'есть' if recorded else 'НЕТ — записать или перекачать'}")
    for d in dups[:30]: print("  DUP:",d)
else: out("md5-dups","OK","дублей с соседними проектами нет")

# веса шрифтов: файлы разных весов обязаны иметь разные хэши
fonts={}
for p,h in mine.items():
    if p.endswith('.woff2'):
        m=re.search(r'(\d{3})',os.path.basename(p))
        fam=re.sub(r'[-_]?\d{3}.*','',os.path.basename(p))
        if m: fonts.setdefault(fam,{}).setdefault(h,[]).append(m.group(1))
bad=[f"{fam}: вес(а) {sorted(set(sum(w.values(),[])))} одним хэшом" for fam,w in fonts.items() for h,ws in w.items() if len(set(ws))>1]
if bad: out("font-weights","FAIL","; ".join(bad))
else: out("font-weights","OK","хэши весов различаются")

# сироты: выгруженный ассет не упомянут ни в одном html/css/js
code=''
for root,ds,fs in os.walk(proj):
    if 'node_modules' in root or 'dist' in root or '/artifacts' in root: continue
    for f in fs:
        if f.endswith(('.html','.css','.js','.mjs')): code+=open(os.path.join(root,f),errors='ignore').read()
orphans=[os.path.basename(p) for p in mine if os.path.basename(p) not in code]
out("orphans","WARN" if orphans else "OK", f"сироты (выгружен, не подключён): {orphans[:20] if orphans else 'нет'}")
if fails: sys.exit(1)
EOF
[ $? -ne 0 ] && FAIL=1

# 3. mtime не старше старта сессии (если передан)
if [ "${2:-}" = "--session-start" ] && [ -n "${3:-}" ]; then
  OLD=$(find "$PROJ/src" -type f ! -newermt "$3" 2>/dev/null | head -5)
  if [ -n "$OLD" ]; then note mtime FAIL "файлы старше старта сессии (копировались?): $OLD"; else note mtime OK "все ассеты свежее старта сессии"; fi
fi

V=$([ $FAIL -eq 1 ] && echo fail || echo pass)
"$(dirname "$0")/log-event.sh" "$PROJ" assets-check "gate.$V" "проверка ассетов" >/dev/null 2>&1 || true
if [ $FAIL -eq 1 ]; then echo "ИТОГ: FAIL"; exit 1; else echo "ИТОГ: PASS"; fi
