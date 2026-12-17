#!/usr/bin/env python3
"""Takes the README screenshots of the keyboard on a connected phone.
Needs a DEBUG build installed (it has the test box) with Monotap as the active keyboard.
Run: python3 -I tool/screenshots.py   (from the project root). Output: docs/screenshots/*.png"""
import importlib.util
import io
import os
import sys
import time

from PIL import Image

spec = importlib.util.spec_from_file_location('e2e', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'e2e.py'))
e = importlib.util.module_from_spec(spec)
spec.loader.exec_module(e)

OUT = 'docs/screenshots'
os.makedirs(OUT, exist_ok=True)
TOP = int(e.KB_BOTTOM - e.dp(276)) - 6      # just above the strip


def grab(name, extra_top=0):
    png = e.adb('exec-out', 'screencap', '-p', text=False)
    im = Image.open(io.BytesIO(png)).convert('RGB')
    im.crop((0, TOP - extra_top, im.width, im.height)).save(f'{OUT}/{name}.png', optimize=True)
    print('saved', name)


def main():
    e.launch('plain', clip='meeting at 7, bring the charger')
    time.sleep(1.2)
    grab('keyboard-chip')                                   # paste chip on the strip
    e.tap(e.strip_xy(x_frac=0.5))                           # paste it, so the field has text
    e.type_keys('text', ' ok')
    time.sleep(0.4)
    grab('keyboard-letters')

    g = e.key('text', 'G')                                  # swipe down: symbols
    e.swipe(g, (g[0], g[1] + int(e.dp(70))))
    time.sleep(0.5)
    grab('keyboard-symbols')
    e.launch('plain')                                       # back to letters
    time.sleep(1.0)

    k = e.key('text', 'E')                                  # long press: accents popup
    e.sh(f'input motionevent DOWN {k[0]} {k[1]}')
    time.sleep(0.8)
    grab('keyboard-longpress')
    e.sh(f'input motionevent UP {k[0]} {k[1]}')
    time.sleep(0.3)

    e.tap(e.strip_xy(from_right=26))                        # emoji
    time.sleep(2.0)
    grab('keyboard-emoji')

    e.launch('plain', clip='meeting at 7, bring the charger')
    time.sleep(1.0)
    e.tap(e.strip_xy(x_dp=26))                              # clipboard
    time.sleep(0.8)
    grab('keyboard-clipboard')

    e.launch('number')
    time.sleep(1.0)
    grab('keyboard-number')
    e.launch('email')
    time.sleep(1.0)
    grab('keyboard-email')


if __name__ == '__main__':
    main()
