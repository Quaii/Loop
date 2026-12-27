"""Writes the app icons as Icon Composer documents. All show the loop of the app, each drawn in another way. iOS 26 makes the default, dark, clear and tinted looks from them.
Older versions need finished pictures. Xcode adds large ones to every icon, so flat ones are written here too, and tools/small_icons.sh
swaps them in after every build. The small pictures in the settings come from here as well. Run from the project folder: python3 tools/make_icons.py"""
import json, math, os, re, shutil, subprocess, tempfile

PAPER, INK = '#F7F7FA', '#141418'
# The middle of the line, as curves.
START, CURVES = (278, 640), [((452, 606), (690, 432), (676, 286)), ((666, 178), (556, 174), (494, 284)), ((424, 408), (396, 560), (422, 678)), ((450, 804), (612, 806), (748, 660))]
END = (748, 660)

# --- shapes. Icon Composer fills shapes and doesn't draw lines, so every line is written as its outline.
def curve(start, curves, n=48):
    out, a = [start], start
    for b, c, d in curves:
        for i in range(1, n + 1):
            t = i / n; u = 1 - t
            out.append(tuple(u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k] for k in (0, 1)))
        a = d
    return out
LOOP = curve(START, CURVES)

def even(points, step):
    """Points at even distances along a line."""
    out, rest = [points[0]], step
    for a, b in zip(points, points[1:]):
        long = math.dist(a, b)
        while long >= rest and long > 0:
            a = tuple(a[k] + (b[k] - a[k]) * rest / long for k in (0, 1)); out.append(a); long = math.dist(a, b); rest = step
        rest -= long
    return out
def normals(p):
    out = []
    for i in range(len(p)):
        a, b = p[max(i - 1, 0)], p[min(i + 1, len(p) - 1)]; l = math.dist(a, b) or 1
        out.append((-(b[1] - a[1]) / l, (b[0] - a[0]) / l))
    return out
def aside(p, by): return [(x + n[0] * by, y + n[1] * by) for (x, y), n in zip(p, normals(p))]
def circle(x, y, r): return f'M{x - r:.1f} {y:.1f}a{r:.1f} {r:.1f} 0 1 1 {2 * r:.1f} 0a{r:.1f} {r:.1f} 0 1 1 {-2 * r:.1f} 0Z'
def line(p, width):
    """A line with round ends: one box for each short piece and a circle at each joint, all turning the same way so that they add up."""
    r, d = width / 2, ''
    for a, b in zip(p, p[1:]):
        l = math.dist(a, b)
        if l == 0: continue
        nx, ny = -(b[1] - a[1]) / l * r, (b[0] - a[0]) / l * r
        q = [(a[0] - nx, a[1] - ny), (b[0] - nx, b[1] - ny), (b[0] + nx, b[1] + ny), (a[0] + nx, a[1] + ny)]
        d += 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in q) + 'Z'
    return d + ''.join(circle(x, y, r) for x, y in p)
def path(d, fill='{0}'): return f'<path d="{d}" fill="{fill}"/>'
def sized(p, by, middle=(512, 500), to=(512, 512)): return [((x - middle[0]) * by + to[0], (y - middle[1]) * by + to[1]) for x, y in p]
def grade(id, *colors, box='x1="0" y1="0" x2="0" y2="1024" gradientUnits="userSpaceOnUse"'):
    return f'<defs><linearGradient id="{id}" {box}>' + ''.join(f'<stop offset="{i / (len(colors) - 1):.3f}" stop-color="{c}"/>' for i, c in enumerate(colors)) + '</linearGradient></defs>'
def glow(id, x, y, r, color, strength):
    return f'<defs><radialGradient id="{id}" cx="{x}" cy="{y}" r="{r}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{color}" stop-opacity="{strength}"/><stop offset="1" stop-color="{color}" stop-opacity="0"/></radialGradient></defs><circle cx="{x}" cy="{y}" r="{r}" fill="url(#{id})"/>'
BACK = '<rect width="1024" height="1024" fill="{}"/>'

base = [(x - 1, y + 20) for x, y in even(LOOP, 9)]
dot = (END[0] - 1, END[1] + 20)

# --- the icons. A part has a solid color for the light and the dark look, or its own colors. The grey is for the clear and tinted looks, where brightness decides how much is seen.
def part(name, shape, light=None, dark=None, gray=1.0, scenery=False): return dict(name=name, shape=shape, light=light, dark=dark or light, gray=gray, scenery=scenery)
def flame(x, y, w, h):
    p = lambda a, b: f'{x + w * a:.1f} {y + h * b:.1f}'
    return f'M{p(.5,1)}C{p(.77,1)} {p(.94,.85)} {p(.94,.64)}C{p(.94,.48)} {p(.87,.40)} {p(.83,.27)}C{p(.80,.35)} {p(.75,.41)} {p(.68,.40)}C{p(.70,.25)} {p(.60,.13)} {p(.45,.07)}C{p(.47,.23)} {p(.30,.29)} {p(.19,.42)}C{p(.10,.51)} {p(.06,.57)} {p(.06,.66)}C{p(.06,.86)} {p(.23,1)} {p(.5,1)}Z'

def icons():
    yield 'Loop', (PAPER, INK), [part('loop', path(line(base, 104)), INK, PAPER)]
    yield 'Fine', (PAPER, INK), [part('loop', path(line(base, 26)), INK, PAPER)]
    near = sized(base, 1.72, (560, 500), (512, 520))
    yield 'Close', (INK, INK), [part('loop', path(line(near, 176)), PAPER)]
    wide = even(sized(base, 1.08), 9)
    yield 'Lines', (PAPER, INK), [part('blue', path(line(aside(wide, 46), 30)), '#2F86F6', '#4C9BFF', 0.55), part('green', path(line(wide, 30)), '#22B455', '#3DDC6E', 0.78), part('purple', path(line(aside(wide, -46), 30)), '#8B5CF6', '#A78BFA', 1)]
    # Sunrise, night and fire: what they are named after is large behind the loop, and the loop stays whole in front of it.
    # Only what is above the hill, cut exactly along it.
    ground = curve((0, 860), [((220, 760), (420, 900), (640, 850)), ((800, 812), (920, 800), (1024, 830))])
    def above(x, y):
        a, b = next((a, b) for a, b in zip(ground, ground[1:]) if a[0] <= x <= b[0]); return min(y, a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]))
    sun = 'M' + 'L'.join(f'{x:.1f} {above(x, y):.1f}' for x, y in ((512 + 336 * math.cos(i * math.pi / 180), 846 + 336 * math.sin(i * math.pi / 180)) for i in range(360))) + 'Z'
    yield 'Dawn', ('#525677', '#525677'), [
        part('loop', path(line(base, 92), '#FFFFFF')),
        part('sun', grade('u', '#FFE3A6', '#FF9A62', box='x1="0" y1="360" x2="0" y2="900" gradientUnits="userSpaceOnUse"') + path(sun, 'url(#u)'), gray=0.42),
        part('hill', grade('h', '#6B4E5E', '#3A2E40', box='x1="0" y1="760" x2="0" y2="1024" gradientUnits="userSpaceOnUse"') + '<path d="M0 860C220 760 420 900 640 850C800 812 920 800 1024 830L1024 1024L0 1024Z" fill="url(#h)"/>', scenery=True),
        part('glow', glow('g', 512, 820, 620, '#FFB27A', 0.75), scenery=True),
        part('sky', grade('s', '#3F4867', '#75698A', '#BF9685', '#F0A878') + BACK.format('url(#s)'), scenery=True)]
    chance = lambda i, n: (math.sin(i * 127.1 + n * 311.7) * 43758.5453) % 1
    stars = ''.join(f'<circle cx="{chance(i, 1) * 1024:.0f}" cy="{chance(i, 2) * 1024:.0f}" r="{2.5 + chance(i, 3) * 5:.1f}" fill="#FFFFFF" fill-opacity="{0.35 + chance(i, 4) * 0.6:.2f}"/>' for i in range(46))
    moon = grade('m', '#FFF6DC', '#E9D6A8', box='x1="0" y1="140" x2="0" y2="880" gradientUnits="userSpaceOnUse"') + path(circle(512, 512, 372), 'url(#m)')
    yield 'Night', ('#1B2140', '#1B2140'), [part('loop', path(line(base, 92), '#1E2450'), gray=0.12), part('moon', moon, gray=1),
        part('sky', grade('s', '#0B0E22', '#1E2450', '#4A4180') + BACK.format('url(#s)') + stars + glow('g', 512, 512, 560, '#FFE9B8', 0.35), scenery=True)]
    yield 'Fire', ('#1A0F0B', '#1A0F0B'), [
        part('loop', path(line(sized(base, 0.66, to=(512, 640)), 66), '#FFF3D6')),
        part('flame', grade('f', '#FFB02E', '#FF6A1F', '#E2321A', box='x1="0" y1="90" x2="0" y2="950" gradientUnits="userSpaceOnUse"') + path(flame(166, 70, 692, 880), 'url(#f)'), gray=0.45),
        part('dark', glow('g', 512, 620, 640, '#FF5A1F', 0.42), scenery=True)]
    # The line of a heartbeat that turns the loop on its way.
    beat = [(-60, 640), (150, 640), (196, 560), (246, 730), (292, 640), (340, 640)]
    beat = even(beat, 6) + curve((340, 640), [((520, 640), (700, 470), (690, 330)), ((682, 214), (560, 214), (520, 330)), ((470, 480), (520, 640), (700, 640))]) + [(1090, 640)]
    yield 'Pulse', ('#E5383F', '#B3202A'), [part('line', path(line(beat, 58)), '#FFFFFF')]
    strap = even(base, 6)
    def stitches(by):
        p, d = even(aside(strap, by), 6), ''
        for i in range(3, len(p) - 6, 9): d += line(p[i:i + 6], 9)
        return d
    # Where the band crosses itself, the later part lies on top and throws a shadow.
    half = max(range(len(strap)), key=lambda i: -strap[i][1])
    def band(p, by): return path(line(p, 150), '#2B2B31') + path(line(p, 126), '#3A3A42') + path(by, '#D9CDBD')
    def seams(p):
        d = ''
        for by in (46, -46):
            q = even(aside(p, by), 6)
            for i in range(2, len(q) - 6, 9): d += line(q[i:i + 6], 8)
        return d
    under, over = strap[:half + 1], strap[half:]
    yield 'Stitch', ('#E8DCCB', '#8C7B68'), [part('over', band(over, seams(over)), gray=1), part('under', band(under, seams(under)), gray=0.7)]
    # All of one size: a last one that is larger would be a dot again.
    long, beads, at = sum(math.dist(a, b) for a, b in zip(base, base[1:])), '', 0
    fine, laid, r = even(base, 2), [], 34
    step = long / round(long / (r * 2 + 13)) - 0.01
    while at < long:
        i = min(int(at / 2), len(fine) - 1)
        # Where the line crosses itself there is only room for one.
        if all(math.dist(fine[i], b) > r * 1.9 for b in laid): beads += circle(*fine[i], r); laid.append(fine[i])
        at += step
    yield 'Beads', (PAPER, INK), [part('beads', path(beads), INK, PAPER)]

def color(hex): return 'srgb:' + ','.join(f'{int(hex[i:i + 2], 16) / 255:.5f}' for i in (1, 3, 5)) + ',1.00000'
def svg(inner): return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{inner}</svg>\n'
def solid(light, dark): return [{'value': {'solid': color(light)}}, {'appearance': 'dark', 'value': {'solid': color(dark)}}]
def grey(v): return {'appearance': 'tinted', 'value': {'solid': f'gray:{v:.5f},1.00000'}}

OLDER, SMALL, INFO = 'tools/OlderIcons.xcassets', 'App/IconPictures.xcassets', {'info': {'author': 'xcode', 'version': 1}}
for folder in (OLDER, SMALL, 'AppIcons'): shutil.rmtree(folder, ignore_errors=True); os.makedirs(folder)
for folder in (OLDER, SMALL): json.dump(INFO, open(folder + '/Contents.json', 'w'))
jobs, work = [], tempfile.mkdtemp()
for name, (light, dark), parts in icons():
    own = 'AppIcon' if name == 'Loop' else 'Icon' + name
    folder = f'AppIcons/{own}.icon'
    os.makedirs(folder + '/Assets')
    layers = []
    for p in parts:
        open(f'{folder}/Assets/{p["name"]}.svg', 'w').write(svg(p['shape'].replace('{0}', '#000000')))
        layer = {'name': p['name'], 'image-name': p['name'] + '.svg'}
        if p['light']: layer['fill-specializations'] = solid(p['light'], p['dark']) + [grey(p['gray'])]
        elif p['scenery']: layer['hidden-specializations'] = [{'appearance': 'tinted', 'value': True}]; layer['glass'] = False
        else: layer['fill-specializations'] = [{'value': 'automatic'}, grey(p['gray'])]
        layers.append(layer)
    front, back = [l for l, p in zip(layers, parts) if not p['scenery']], [l for l, p in zip(layers, parts) if p['scenery']]
    groups = [{'layers': front, 'shadow': {'kind': 'neutral', 'opacity': 0.4}, 'translucency': {'enabled': False, 'value': 0.5}}]
    if back: groups.append({'layers': back, 'shadow': {'kind': 'none', 'opacity': 0}, 'translucency': {'enabled': False, 'value': 0.5}})
    json.dump({'fill-specializations': solid(light, dark), 'groups': groups, 'supported-platforms': {'squares': 'shared'}}, open(folder + '/icon.json', 'w'), indent=2)
    flat, images = f'{OLDER}/{own}.appiconset', []
    os.makedirs(flat)
    for look in ('light', 'dark', 'tinted'):
        inner = BACK.format({'light': light, 'dark': dark, 'tinted': '#000000'}[look])
        for p in reversed(parts):
            if look != 'tinted': inner += p['shape'].replace('{0}', p[look] or '')
            elif not p['scenery']:
                g = '#' + f'{round(p["gray"] * 255):02X}' * 3
                inner += re.sub(r'<circle[^>]*url[^>]*>', '', re.sub(r'fill="[^"]*"', f'fill="{g}"', re.sub(r'<defs>.*?</defs>(<circle[^>]*url[^>]*>)?', '', p['shape'])))
        file, source = f'{own}-{look}.png', f'{work}/{own}-{look}.svg'
        open(source, 'w').write(svg(inner))
        jobs += [source, f'{flat}/{file}']
        images.append({'filename': file, 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024', **({'appearances': [{'appearance': 'luminosity', 'value': look}]} if look != 'light' else {})})
    json.dump({'images': images, **INFO}, open(flat + '/Contents.json', 'w'), indent=1)
subprocess.run(['swift', 'tools/render.swift', *jobs], check=True)
for name in os.listdir(OLDER):
    if not name.endswith('.appiconset'): continue
    own = name.split('.')[0]; to = f'{SMALL}/Picture{own}.imageset'; os.makedirs(to); images = []
    for look in ('light', 'dark'):
        subprocess.run(['sips', '-Z', '192', f'{OLDER}/{name}/{own}-{look}.png', '--out', f'{to}/{look}.png'], check=True, capture_output=True)
        images.append({'filename': look + '.png', 'idiom': 'universal', 'scale': '3x', **({'appearances': [{'appearance': 'luminosity', 'value': 'dark'}]} if look == 'dark' else {})})
    json.dump({'images': images, **INFO}, open(to + '/Contents.json', 'w'), indent=1)

# --- the Mac app has one icon: the same loop on a dark tile that stands free, as macOS wants it.
MAC = 'Mac/Icon.xcassets/AppIcon.appiconset'
tile = grade('t', '#23232A', '#0C0C10', box='x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse"') + '<rect x="100" y="100" width="824" height="824" rx="186" fill="url(#t)"/>'
open(work + '/mac.svg', 'w').write(svg(tile + path(line(sized(base, 0.805, (512, 507)), 84), PAPER)))
subprocess.run(['swift', 'tools/render.swift', '--clear', work + '/mac.svg', MAC + '/1024.png'], check=True)
for side in (16, 32, 64, 128, 256, 512): subprocess.run(['sips', '-Z', str(side), MAC + '/1024.png', '--out', f'{MAC}/{side}.png'], check=True, capture_output=True)
