"""Fetches the pictures of the people and apps on the credits and the import page and builds them into the app.
Run: python3 -I tools/app_pictures.py     Needs Pillow. The app looks for newer ones by itself, see App/System/KeptPicture.swift."""
import io, json, os, re, subprocess
from PIL import Image
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
C, raw = 'App/Screens/AppPictures.xcassets', 'https://raw.githubusercontent.com/'
want = {u: ('https://github.com/%s.png?size=192' % u, 1) for u in ['ryanbr', 'DX23876', 'b-nnett', 'johnmiddleton12', 'OpenStrap', 'majcheradam', 'kbank918', 'gdorgian', 'hackyguru', 'adidshaft']}
# How much of the middle is shown: some icons have a wide margin.
want |= {'app-noop': (raw + 'ryanbr/noop/HEAD/Tools/noop_icon_1024.png', .94), 'app-aura': (raw + 'gdorgian/aura/HEAD/images/icon.png', .94), 'app-zhoop': (raw + 'hackyguru/zhoop/HEAD/docs/assets/zhoop-icon.png', 1),
         'app-forge': (raw + 'DX23876/noop_forge/HEAD/Strand/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512.png', 1),
         'app-atria': (raw + 'adidshaft/atria/HEAD/Atria/Atria/Assets.xcassets/AppIcon.appiconset/icon-1024.png', .62)}
known = {}
for name, (url, zoom) in want.items():
    got = subprocess.run(['curl', '-sfL', '-w', '%{stderr}%header{etag}', url], capture_output=True, check=True)
    data, tag = got.stdout, re.search(r'(W/)?"[^"]+"', got.stderr.decode()).group(0)
    m = Image.open(io.BytesIO(data)).convert('RGB'); w, h = m.size; s = int(min(w, h) * zoom)
    m = m.crop(((w - s) // 2, (h - s) // 2, (w + s) // 2, (h + s) // 2)).resize((192, 192), Image.LANCZOS)
    d = f'{C}/{name}.imageset'; os.makedirs(d, exist_ok=True)
    for f in os.listdir(d): os.remove(f'{d}/{f}')
    m.save(f'{d}/{name}.png', optimize=True)
    json.dump({'images': [{'filename': name + '.png', 'idiom': 'universal', 'scale': '3x'}], 'info': {'author': 'xcode', 'version': 1}}, open(d + '/Contents.json', 'w'))
    known[name] = {'url': url, 'zoom': zoom, 'tag': tag}
json.dump(known, open('App/Screens/pictures.json', 'w'), indent=1, sort_keys=True)
print(len(known), 'pictures')
