"""The text of a release on GitHub, always in the same form.
New, Improved and Fixed come from App/Screens/WhatsNew.swift, so the app and GitHub say the same.
docs/releases/<version>/ can hold more:
  intro.md              one or two sentences on top
  notes.md              what to know, such as values that read differently now
  before-<name>.png and after-<name>.png     shown side by side. <name> becomes the title: alarm-page is "Alarm page"
  new-<name>.png        a picture of something that wasn't there before
Run: python3 -I tools/release.py 0.44           shows the text
     python3 -I tools/release.py 0.44 --publish creates the release, or updates its text if there is one"""
import glob, os, re, subprocess, sys, tempfile
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
v = sys.argv[1]; folder = f'docs/releases/{v}'; repo = 'https://github.com/Quaii/Loop'
code = open('App/Screens/WhatsNew.swift', encoding='utf-8').read()
versions = re.findall(r'Release\(version: "([\d.]+)"', code)
assert v in versions, f'no entry for {v} in WhatsNew.swift'
entry = code.split(f'Release(version: "{v}"', 1)[1].split('Release(version:', 1)[0]
notes = [(k or 'new', t) for k, t in re.findall(r'Note\((?:\.(new|better|fixed), )?icon:.*?text: tr\("((?:[^"\\]|\\.)*)"\)', entry)]
assert notes and len(notes) == entry.count('Note('), 'a line of the entry could not be read'
def read(name):
    p = f'{folder}/{name}.md'; return open(p, encoding='utf-8').read().strip() if os.path.exists(p) else ''
def title(p): return re.sub(r'^(before|after|new)-', '', os.path.basename(p)[:-4]).replace('-', ' ').capitalize()
def image(p, w): return f'<img src="{repo}/blob/main/{p}?raw=true" width="{w}" alt="{title(p)}">'
out = [read('intro')]
for kind, name in (('new', 'New'), ('better', 'Improved'), ('fixed', 'Fixed')):
    lines = ['- ' + t.replace('\\"', '"') for k, t in notes if k == kind]
    if lines: out.append(f'## {name}\n\n' + '\n'.join(lines))
    if kind == 'new' and (p := sorted(glob.glob(f'{folder}/new-*.png'))): out.append('<p>' + ' '.join(image(x, 260) for x in p) + '</p>')
pairs = [(b, b.replace('/before-', '/after-')) for b in sorted(glob.glob(f'{folder}/before-*.png'))]
for b, a in pairs: assert os.path.exists(a), f'{a} is missing'
if pairs: out.append('## Before and after\n\n' + '\n\n'.join(f'**{title(b)}**\n\n| Before | {v} |\n|---|---|\n| {image(b, 260)} | {image(a, 260)} |' for b, a in pairs))
if read('notes'): out.append('## Good to know\n\n' + read('notes'))
older = versions[versions.index(v) + 1:]; tags = subprocess.run(['git', 'tag'], capture_output=True, text=True).stdout.split()
last = next((o for o in older if 'v' + o in tags), None)
out.append('## Download\n\n'
           f'- **iPhone:** `Loop-{v}.ipa`, to be signed with your own Apple Account. Keep the app extensions when the tool asks.\n'
           f'- **Mac:** `Loop-{v}-Mac.zip`\n\nHow to install both is in the [README]({repo}#download).'
           + (f' All changes in the code: [{last} to {v}]({repo}/compare/v{last}...v{v}).' if last else ''))
text = '\n\n'.join(x for x in out if x) + '\n'
if '--publish' not in sys.argv: print(text); sys.exit()
def git(*a): return subprocess.run(['git', *a], capture_output=True, text=True).stdout.strip()
assert git('branch', '--show-current') == 'main', 'releases are published from main, see docs/RELEASING.md'
assert git('ls-remote', 'origin', f'refs/tags/v{v}'), f'the tag v{v} is not pushed yet'
gh = next((p for p in ('/opt/homebrew/bin/gh', '/usr/local/bin/gh') if os.path.exists(p)), 'gh')
files = [os.path.expanduser(f'~/Downloads/Loop-{v}{e}') for e in ('.ipa', '-Mac.zip')]
with tempfile.NamedTemporaryFile('w', suffix='.md', encoding='utf-8') as f:
    f.write(text); f.flush()
    if subprocess.run([gh, 'release', 'view', 'v' + v], capture_output=True).returncode == 0:
        subprocess.run([gh, 'release', 'edit', 'v' + v, '--notes-file', f.name], check=True)
    else:
        for p in files: assert os.path.exists(p), f'{p} is missing'
        subprocess.run([gh, 'release', 'create', 'v' + v, *files, '--verify-tag', '--title', f'Loop {v}', '--notes-file', f.name], check=True)
