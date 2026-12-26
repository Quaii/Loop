"""Writes the app icon in every color as Icon Composer documents. iOS 26 makes the default, dark, clear and tinted looks from them.
Older versions need finished pictures. Xcode adds large ones to every icon, so flat ones are written here too, and tools/small_icons.sh
swaps them in after every build. Run from the project folder: python3 tools/make_icons.py"""
import json, os, shutil, subprocess, tempfile

PAPER, INK = '#F7F7FA', '#141418'
# The color of the dot on the light and on the dark icon.
COLORS = {
    'Green': ('#22B455', '#3DDC6E'), 'Mono': ('#8E8E93', '#8E8E93'), 'Blue': ('#007AFF', '#0A84FF'), 'Purple': ('#8B5CF6', '#A78BFA'), 'Pink': ('#FF2D55', '#FF375F'),
    'Red': ('#E5484D', '#FF6369'), 'Orange': ('#FF8A00', '#FF9F0A'), 'Yellow': ('#F5B800', '#FFD60A'), 'Teal': ('#1FA2B8', '#40C8E0'),
}
# The app draws the same shapes in AppMark.
# The outline of a line 104 wide, because Icon Composer fills shapes and doesn't draw lines.
LOOP = '<path d="M690.4 189.5 C711.7 212.8 724.3 244.3 727.8 281.1 C732.3 328.7 718.0 377.5 688.4 425.4 C662.8 466.9 625.9 507.5 580.7 545.0 C545.7 574.1 506.6 600.5 466.1 622.7 C467.4 637.9 469.7 652.6 472.8 666.7 C480.8 703.0 504.3 720.3 542.8 719.0 C592.1 717.4 653.9 684.8 710.0 624.6 C729.5 603.5 762.4 602.4 783.4 622.0 C804.5 641.5 805.6 674.4 786.0 695.4 C712.4 774.5 625.7 820.4 546.2 823.0 C458.8 825.8 390.4 775.5 371.2 689.2 C369.7 682.3 368.4 675.4 367.3 668.3 C340.2 678.4 313.5 686.0 288.0 691.0 C259.8 696.5 232.5 678.2 227.0 650.0 C221.5 621.8 239.8 594.5 268.0 589.0 C297.2 583.3 328.9 572.9 361.1 559.0 C365.6 458.5 396.3 351.4 448.7 258.5 C486.7 191.0 545.4 150.0 605.6 151.3 C638.2 151.9 668.2 165.3 690.4 189.5 ZM577.0 265.3 C563.6 274.7 550.6 289.6 539.3 309.6 C506.4 367.8 483.7 432.8 472.6 496.3 C487.1 486.5 501.1 476.0 514.3 465.0 C588.7 403.2 628.8 338.3 624.2 291.0 L624.2 290.8 C622.8 275.4 618.7 265.3 613.7 259.8 C610.9 256.7 607.8 255.3 603.4 255.2 C596.4 255.1 587.2 258.2 577.0 265.3 ZM727.8 281.2 L727.8 281.1 C727.8 281.1 727.8 281.1 727.8 281.0 Z" fill="{0}"/>'
DOT = '<circle cx="748" cy="660" r="72" fill="{0}"/>'

def color(hex): return 'srgb:' + ','.join(f'{int(hex[i:i + 2], 16) / 255:.5f}' for i in (1, 3, 5)) + ',1.00000'
def fill(light, dark, gray=None):
    looks = [{'value': {'solid': color(light)}}, {'appearance': 'dark', 'value': {'solid': color(dark)}}]
    # In the clear and tinted looks brightness decides how much is seen. A black line would be gone.
    return looks + ([{'appearance': 'tinted', 'value': {'solid': f'gray:{gray:.5f},1.00000'}}] if gray else [])
def svg(inner, back=''): return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{back}<g transform="translate(-1 20)">{inner}</g></svg>\n'

OLDER, INFO = 'tools/OlderIcons.xcassets', {'info': {'author': 'xcode', 'version': 1}}
for folder in (OLDER, 'AppIcons'): shutil.rmtree(folder, ignore_errors=True); os.makedirs(folder)
json.dump(INFO, open(OLDER + '/Contents.json', 'w'))
jobs, work = [], tempfile.mkdtemp()
for name, (light, dark) in COLORS.items():
    own = 'AppIcon' if name == 'Green' else 'Icon' + name
    folder = f'AppIcons/{own}.icon'
    os.makedirs(folder + '/Assets')
    for part, shape in (('loop', LOOP), ('dot', DOT)): open(f'{folder}/Assets/{part}.svg', 'w').write(svg(shape.format('#000000')))
    layer = lambda part, *looks: {'name': part, 'image-name': part + '.svg', 'fill-specializations': fill(*looks)}
    json.dump({
        'fill-specializations': fill(PAPER, INK),
        'groups': [{'layers': [layer('dot', light, dark, 0.62), layer('loop', INK, PAPER, 1)], 'shadow': {'kind': 'neutral', 'opacity': 0.4}, 'translucency': {'enabled': False, 'value': 0.5}}],
        'supported-platforms': {'squares': 'shared'},
    }, open(folder + '/icon.json', 'w'), indent=2)
    flat, images = f'{OLDER}/{own}.appiconset', []
    os.makedirs(flat)
    for look, (paper, dot, loop) in ((None, (PAPER, light, INK)), ('dark', (INK, dark, PAPER)), ('tinted', ('#000000', '#9E9E9E', '#FFFFFF'))):
        file, source = f"{own}-{look or 'light'}.png", f"{work}/{own}-{look or 'light'}.svg"
        open(source, 'w').write(svg(LOOP.format(loop) + DOT.format(dot), f'<rect width="1024" height="1024" fill="{paper}"/>'))
        jobs += [source, f'{flat}/{file}']
        images.append({'filename': file, 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024', **({'appearances': [{'appearance': 'luminosity', 'value': look}]} if look else {})})
    json.dump({'images': images, **INFO}, open(flat + '/Contents.json', 'w'), indent=1)
subprocess.run(['swift', 'tools/render.swift', *jobs], check=True)
