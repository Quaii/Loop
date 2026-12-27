"""Adds texts to the catalog. Each line of the file is: English|de|fr|es|pt-BR|pl|ru|ar|zh-Hans|ja|ko
Run: python3 -I tools/words.py lines.txt      Without a file it lists the texts in the code that have no translation."""
import glob, json, os, re, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
P, L = 'Localization/Localizable.xcstrings', ['de', 'fr', 'es', 'pt-BR', 'pl', 'ru', 'ar', 'zh-Hans', 'ja', 'ko']
cat = json.load(open(P, encoding='utf-8')); S = cat['strings']
if len(sys.argv) > 1:
    unit = lambda v: {'stringUnit': {'state': 'translated', 'value': v}}
    holes = lambda s: sorted(re.findall(r'%(?:lld|@|%)', s))
    for line in open(sys.argv[1], encoding='utf-8'):
        p = line.rstrip('\n').split('|')
        if len(p) < 2: continue
        assert len(p) == 11 and all(x.strip() for x in p), (len(p), p[0])
        assert all(holes(x) == holes(p[0]) for x in p), p[0]
        S[p[0]] = {'extractionState': 'manual', 'localizations': {'en': unit(p[0]), **{l: unit(x) for l, x in zip(L, p[1:])}}}
    cat['strings'] = dict(sorted(S.items())); json.dump(cat, open(P, 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
shapes = {re.sub(r'%(?:lld|@)', '\0', k) for k in S}
call = re.compile(r'(?:\btr|\bText|\bToggle|\bButton|\bMainButton|\bNote|\bLabeledContent|\bSettingsSection|\bRowPicker|\bQuickTile|\bPart|\bTile|accessibilityLabel)\("((?:[^"\\]|\\\((?:[^()"]|"[^"]*"|\((?:[^()"]|"[^"]*"|\([^()]*\))*\))*\)|\\.)+)"')
hole = re.compile(r'\\\((?:[^()"]|"[^"]*"|\((?:[^()"]|"[^"]*"|\([^()]*\))*\))*\)')
for f in sorted(glob.glob('App/**/*.swift', recursive=True)):
    for m in call.finditer(open(f, encoding='utf-8').read()):
        k = hole.sub('\0', m[1]).replace('\\"', '"').replace('\\n', '\n')
        if re.search('[A-Za-z]{2}', k) and k not in shapes and k.replace('%', '%%') not in shapes: print('no translation:', os.path.basename(f), repr(m[1])[:110])
print(len(S), 'texts')
