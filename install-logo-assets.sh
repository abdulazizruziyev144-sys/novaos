#!/usr/bin/env bash
# Build the boot splash, boot-menu images and fastfetch logo in profile-v0.2 from assets/novaos-logo.png.
set -Eeuo pipefail
shopt -s inherit_errexit
HERE=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
# shellcheck source=lib-v0.2.sh
. "$HERE/scripts/lib-v0.2.sh"
LOGO=${LOGO:-$HERE/assets/novaos-logo.png}
P=$HERE/profile-v0.2
[[ -f $LOGO ]] || die "no logo at $LOGO"
[[ -d $P/airootfs ]] || die "run scripts/prepare-v0.2.sh first"
python3 -c 'import PIL' 2>/dev/null || die "missing dependency: sudo pacman -S --needed python-pillow"

python3 - "$LOGO" "$P" <<'PY'
import os, sys
from PIL import Image, ImageDraw

src, profile = sys.argv[1:3]
root = os.path.join(profile, 'airootfs')
BG, TEAL, TEXT, SURFACE = (17, 17, 27, 255), (148, 226, 213, 255), (205, 214, 244, 255), (30, 30, 46, 255)
im = Image.open(src).convert('RGBA')
alpha = im.getchannel('A')
box = alpha.point(lambda v: 255 if v > 8 else 0).getbbox()
if not box:
    sys.exit('the logo is fully transparent')
if alpha.getextrema()[0] > 8:
    print('WARNING: the logo has no transparency and will show as a box', file=sys.stderr)
logo = im.crop(box)

def out(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if os.path.lexists(path):
        os.remove(path)
    return path

def fit(n):
    m = logo.copy()
    m.thumbnail((n, n), Image.LANCZOS)
    return m

def centred(size, n):
    canvas = Image.new('RGBA', size, BG)
    m = fit(n)
    canvas.alpha_composite(m, ((size[0] - m.width) // 2, (size[1] - m.height) // 2))
    return canvas.convert('RGB')

def shape(size, draw):  # drawn 4x and scaled down for smooth edges
    big = Image.new('RGBA', (size[0] * 4, size[1] * 4), (0, 0, 0, 0))
    draw(ImageDraw.Draw(big), big.width, big.height)
    return big.resize(size, Image.LANCZOS)

def write(rel, text):
    with open(out(os.path.join(root, rel)), 'w') as fh:
        fh.write(text)

fit(512).save(out(f'{root}/usr/share/novaos/logo.png'))
theme = 'usr/share/plymouth/themes/novaos-splash'
fit(280).save(out(f'{root}/{theme}/logo.png'))
shape((12, 12), lambda d, w, h: d.ellipse([0, 0, w - 1, h - 1], fill=TEAL)).save(out(f'{root}/{theme}/dot.png'))
shape((10, 10), lambda d, w, h: d.ellipse([0, 0, w - 1, h - 1], fill=TEXT)).save(out(f'{root}/{theme}/bullet.png'))
shape((300, 40), lambda d, w, h: d.rounded_rectangle([3, 3, w - 4, h - 4], radius=40, fill=SURFACE, outline=TEAL, width=6)
      ).save(out(f'{root}/{theme}/entry.png'))
centred((1024, 768), 280).save(out(f'{root}/usr/share/novaos/boot.png'))  # installed GRUB background
centred((640, 480), 176).save(out(f'{profile}/syslinux/splash.png'))       # live BIOS background

# plain ASCII (the Linux console font has no braille). Dark outlines stay blank so the N reads.
cols = 40
rows = max(1, round(cols * logo.height / logo.width * 0.5))
px = logo.resize((cols * 8, rows * 16), Image.LANCZOS).load()

def is_dark(p):
    return 0.3 * p[0] + 0.59 * p[1] + 0.11 * p[2] < 90

lines = []
for row in range(rows):
    line, last = '', None
    for col in range(cols):
        solid = [p for p in (px[col * 8 + x, row * 16 + y] for y in range(16) for x in range(8)) if p[3] > 128]
        light = [p for p in solid if not is_dark(p)]
        if len(solid) < 48 or len(light) < len(solid) / 2:
            line += ' '
            continue
        if sum(min(p[:3]) > 225 for p in solid) > 0.4 * len(solid):
            char, colour = '@', 1
        elif sum(p[1] > p[2] for p in light) > len(light) / 2:
            char, colour = '=', 3
        else:
            char, colour = '+', 2
        if colour != last:
            line, last = line + f'${colour}', colour
        line += char
    lines.append(line.rstrip())
write('usr/share/novaos/logo.txt', '\n'.join(lines) + '\n')

config = '''{
  "logo": {
    "type": "file",
    "source": "/usr/share/novaos/logo.txt",
    "color": { "1": "97", "2": "38;2;137;220;235", "3": "38;2;148;226;213" },
    "padding": { "top": 1, "right": 3 }
  },
  "display": { "separator": "  ", "color": { "keys": "38;2;148;226;213", "title": "38;2;137;220;235" } },
  "modules": ["title", "separator", "os", "host", "kernel", "uptime", "packages", "shell", "terminal",
              "cpu", "gpu", "memory", "disk", "localip", "break", "colors"]
}
'''
write('etc/xdg/fastfetch/config.jsonc', config)
write('etc/skel/.config/fastfetch/config.jsonc', config)

write(f'{theme}/novaos-splash.plymouth', '''[Plymouth Theme]
Name=NovaOS Splash
Description=NovaOS logo boot splash
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/novaos-splash
ScriptFile=/usr/share/plymouth/themes/novaos-splash/novaos-splash.script
''')
write(f'{theme}/novaos-splash.script', '''Window.SetBackgroundTopColor(0.067, 0.067, 0.106);
Window.SetBackgroundBottomColor(0.067, 0.067, 0.106);
center_x = Window.GetX() + Window.GetWidth() / 2;
center_y = Window.GetY() + Window.GetHeight() / 2;

logo_image = Image("logo.png");
logo = Sprite(logo_image);
logo.SetX(Math.Int(center_x - logo_image.GetWidth() / 2));
logo.SetY(Math.Int(center_y - logo_image.GetHeight() / 2));
below = center_y + logo_image.GetHeight() / 2 + 32;

dot_image = Image("dot.png");
for (i = 0; i < 3; i++) {
    dots[i] = Sprite(dot_image);
    dots[i].SetX(Math.Int(center_x - 30 + i * 24));
    dots[i].SetY(Math.Int(below));
}

// LUKS passphrase: the splash hides the console, so the theme must draw the prompt
entry_image = Image("entry.png");
entry = Sprite(entry_image);
entry.SetX(Math.Int(center_x - entry_image.GetWidth() / 2));
entry.SetY(Math.Int(below + 28));
entry.SetZ(1);
entry.SetOpacity(0);
bullet_image = Image("bullet.png");
for (i = 0; i < 20; i++) {
    bullets[i] = Sprite(bullet_image);
    bullets[i].SetX(Math.Int(center_x - 135 + i * 14));
    bullets[i].SetY(Math.Int(below + 43));
    bullets[i].SetZ(2);
    bullets[i].SetOpacity(0);
}

tick = 0;
fun refresh() {
    global.tick++;
    global.logo.SetOpacity(0.88 + 0.12 * Math.Sin(global.tick / 20));
    for (i = 0; i < 3; i++)
        global.dots[i].SetOpacity(0.2 + 0.8 * Math.Abs(Math.Sin(global.tick / 14 - i * 0.6)));
}
Plymouth.SetRefreshFunction(refresh);

fun hide_prompt() {
    global.entry.SetOpacity(0);
    for (i = 0; i < 20; i++)
        global.bullets[i].SetOpacity(0);
}

fun ask_password(prompt, count) {
    global.entry.SetOpacity(1);
    for (i = 0; i < 20; i++) {
        if (i < count) global.bullets[i].SetOpacity(1);
        else global.bullets[i].SetOpacity(0);
    }
}
Plymouth.SetDisplayPasswordFunction(ask_password);
Plymouth.SetDisplayNormalFunction(hide_prompt);
''')
write('etc/plymouth/plymouthd.conf', '[Daemon]\nTheme=novaos-splash\nShowDelay=0\nDeviceTimeout=8\n')
PY
log "logo assets installed into profile-v0.2"
