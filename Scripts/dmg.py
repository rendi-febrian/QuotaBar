"""Finder layout for dmgbuild. Supply the path to the notarized .app with -D app=…"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

app = Path(defines['app']).resolve()
assert app.name == 'QuotaBar.app' and app.is_dir()
files = [str(app)]
symlinks = {'Applications': '/Applications'}
badge_icon = str(app / 'Contents/Resources/AppIcon.icns')
format = 'UDZO'
filesystem = 'HFS+'
volume_name = 'QuotaBar'
window_rect = ((240, 190), (580, 352))
show_toolbar = False
show_status_bar = False
show_pathbar = False
show_sidebar = False
show_tab_view = False
default_view = 'icon-view'
icon_size = 100
text_size = 13
icon_locations = {'QuotaBar.app': (143, 173), 'Applications': (437, 173)}

# Keep the label area bright enough for Finder's black icon captions.
def artwork(scale):
    im = Image.new('RGB', (580*scale, 352*scale))
    draw = ImageDraw.Draw(im)
    for y in range(im.height):
        t = y/im.height
        draw.line((0, y, im.width, y), fill=(int(244-16*t), int(249-9*t), int(255-4*t)))
    def text(y, value, size, color, bold=False):
        font = ImageFont.truetype('/System/Library/Fonts/HelveticaNeue.ttc', size*scale, index=int(bold))
        draw.text((290*scale, y*scale), value, font=font, fill=color, anchor='mm')
    text(41, 'QuotaBar', 28, '#192646', True)
    text(77, 'Seret QuotaBar ke folder Applications.', 15, '#405473')
    for i, color in enumerate(('#9FDDD9', '#58BEBE', '#198F9D')):
        x = 268+i*16
        draw.line([(x*scale, 162*scale), ((x+11)*scale, 173*scale), (x*scale, 184*scale)],
                  fill=color, width=4*scale, joint='curve')
    text(300, 'Buka aplikasi, lalu klik ikon meter di menu bar.', 14, '#405473')
    return im

background = str(Path('.build/QuotaBar-bg.png').resolve())
artwork(1).save(background)
artwork(2).save(background.replace('.png', '@2x.png'))
