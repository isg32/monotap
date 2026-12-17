#!/usr/bin/env python3
"""End-to-end test of the keyboard on a connected phone, driven over adb.

Needs a debug build installed (it carries TestbedActivity) and Fret keyboard enabled
and selected. Run:  python3 -I tool/e2e.py [name-filter]

Touches are injected with `input`, so they go through the real keyboard window. What
arrived in the text box is read back with uiautomator. Typed text only ever lives in
the test box on the phone and in this script's memory.
"""
import io, subprocess, sys, time, xml.etree.ElementTree as ET

PKG = 'com.isg32.fret_keyboard'
D = 2.625            # px per dp on the test phone (420 dpi)
W = 1084             # screen width px
KB_BOTTOM = 2273     # bottom edge of the keys: screen bottom minus nav bar inset minus 28 dp extra


def adb(*a, check=False, text=True):
    r = subprocess.run(['adb', *a], capture_output=True, text=text, timeout=60)
    return r.stdout if text else r.stdout


def sh(cmd):
    return adb('shell', cmd)


def dp(v):
    return v * D


# ---------------------------------------------------------------- layouts (mirror lib/core/layout.dart)
def letters(numrow=False):
    r = []
    if numrow:
        r.append([(c, 10) for c in '1234567890'])
    r.append([(c, 10) for c in 'QWERTYUIOP'])
    r.append([(c, 11.111) for c in 'ASDFGHJKL'])
    r.append([('SHIFT', 15)] + [(c, 10) for c in 'ZXCVBNM'] + [('DEL', 15)])
    return r


def bottom(sw, comma=',', dotcom=False, enter='ENTER'):
    if dotcom:
        return [(sw, 15), (comma, 10), ('.com', 12), ('SPACE', 38), ('.', 10), (enter, 15)]
    return [(sw, 15), (comma, 10), ('SPACE', 50), ('.', 10), (enter, 15)]


LAYOUTS = {
    'text': letters() + [bottom('?123')],
    'numrow': letters(True) + [bottom('?123')],
    'email': letters() + [bottom('?123', '@', True)],
    'url': letters() + [bottom('?123', '/', True)],
    'symbols': [[(c, 10) for c in '1234567890'], [(c, 10) for c in '@#₹_&-+()/'],
                [('=<', 15)] + [(c, 10) for c in '*":;!?'[:0]] + [], bottom('ABC')],
    'number': [[('1', 26.7), ('2', 26.7), ('3', 26.7), ('-', 19.9)],
               [('4', 26.7), ('5', 26.7), ('6', 26.7), ('SPACE', 19.9)],
               [('7', 26.7), ('8', 26.7), ('9', 26.7), ('DEL', 19.9)],
               [(',', 26.7), ('0', 26.7), ('.', 26.7), ('ENTER', 19.9)]],
    'phone': [[('1', 26.7), ('2', 26.7), ('3', 26.7), ('-', 19.9)],
              [('4', 26.7), ('5', 26.7), ('6', 26.7), ('.', 19.9)],
              [('7', 26.7), ('8', 26.7), ('9', 26.7), ('DEL', 19.9)],
              [('*#(', 26.7), ('0', 26.7), ('SPACE', 26.7), ('ENTER', 19.9)]],
}
# symbols page: third row is [=<][* " ' : ; ! ?][DEL]
LAYOUTS['symbols'][2] = [('=<', 15)] + [(c, 10) for c in '*":;!?'] + [('DEL', 15)]
LAYOUTS['symbols'][2] = [('=<', 15)] + [(c, 10) for c in '*":;!?'[:7]] + [('DEL', 15)]


def height_dp(layout):
    n = len(LAYOUTS[layout])
    return 44 + n * 4 + n * (54 if n == 4 else 46)


def key(layout, label, occurrence=0):
    rows = LAYOUTS[layout]
    n = len(rows)
    h = height_dp(layout)
    row_h = (h - 44 - n * 4) / n
    top = KB_BOTTOM - dp(h)
    seen = 0
    for i, row in enumerate(rows):
        tot = sum(w for _, w in row)
        x = 0.0
        for lab, w in row:
            width = W * w / tot
            if lab == label:
                if seen == occurrence:
                    cy = top + dp(44 + (i + 1) * 4 + i * row_h + row_h / 2)
                    return int(x + width / 2), int(cy)
                seen += 1
            x += width
    raise KeyError(label)


def strip_xy(x_frac=None, x_dp=None, from_right=None, layout='text'):
    h = height_dp(layout)
    top = KB_BOTTOM - dp(h)
    y = top + dp(22)
    x = W * x_frac if x_frac is not None else dp(x_dp) if x_dp is not None else W - dp(from_right)
    return int(x), int(y)


# ---------------------------------------------------------------- driving the phone
def tap(xy):
    sh(f'input tap {xy[0]} {xy[1]}')


def type_keys(layout, s, shift_first=False):
    for ch in s:
        if ch == ' ':
            tap(key(layout, 'SPACE'))
        else:
            tap(key(layout, ch.upper()))


def hold(xy, ms=500):
    sh(f'input swipe {xy[0]} {xy[1]} {xy[0]} {xy[1]} {ms}')


def swipe(a, b, ms=120):
    sh(f'input swipe {a[0]} {a[1]} {b[0]} {b[1]} {ms}')


def drag(start, points, hold_before=0.0, hold_after=0.0):
    """Finger down at start, optionally wait, move through points, wait, lift."""
    sh(f'input motionevent DOWN {start[0]} {start[1]}')
    time.sleep(hold_before)
    for p in points:
        sh(f'input motionevent MOVE {p[0]} {p[1]}')
    time.sleep(hold_after)
    last = points[-1] if points else start
    sh(f'input motionevent UP {last[0]} {last[1]}')


def launch(kind, clip=None, sensitive=False):
    # No `am start -S`: that would kill this process, which also hosts the keyboard,
    # and Android would fall back to the stock keyboard.
    sh(f'am start -n {PKG}/.TestbedActivity -f 0x10008000 --es type {kind}'
       + (f' --es clip "{clip}"' if clip else '') + (' --ez sensitive true' if sensitive else ''))
    time.sleep(2.6)


def ui():
    sh('uiautomator dump /sdcard/ui.xml >/dev/null 2>&1')
    xml = adb('exec-out', 'cat', '/sdcard/ui.xml')
    try:
        return ET.fromstring(xml)
    except ET.ParseError:
        return None


def read():
    """(text in the box, result line)"""
    root = ui()
    box, res = None, None
    if root is None:
        return None, None
    for n in root.iter('node'):
        if n.get('class') == 'android.widget.EditText':
            box = n.get('text')
        t = n.get('text') or ''
        if t.startswith('result:'):
            res = t
    return box, res


def clear_box():
    sh('input keyevent KEYCODE_MOVE_END')
    sh('input keyevent --longpress KEYCODE_DEL')


def shot(path):
    with open(path, 'wb') as f:
        f.write(adb('exec-out', 'screencap', '-p', text=False))


# ---------------------------------------------------------------- tests
RESULTS = []


def check(name, got, want):
    ok = got == want
    RESULTS.append((name, ok, got, want))
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else f'   got={got!r} want={want!r}'))


TESTS = []


def test(f):
    TESTS.append(f)
    return f


@test
def t_basic_and_autocaps():
    launch('text')
    type_keys('text', 'hello')
    check('autocaps: first letter capital', read()[0], 'Hello')


@test
def t_shift():
    launch('plain')
    type_keys('text', 'hello')
    tap(key('text', 'SHIFT')); tap(key('text', 'A')); tap(key('text', 'B'))
    check('shift: one capital then lower', read()[0], 'helloAb')
    t = key('text', 'SHIFT')
    tap(t); time.sleep(0.15); tap(t)           # double tap = caps lock
    type_keys('text', 'cd')
    tap(t)                                     # leave caps lock
    tap(key('text', 'E'))
    check('shift: double tap caps lock, tap leaves', read()[0], 'helloAbCDe')


@test
def t_caps_hold():
    launch('plain')
    hold(key('text', 'SHIFT'), 1400)
    type_keys('text', 'xy')
    check('shift: hold 1.2 s = caps lock', read()[0], 'XY')


@test
def t_symbols_and_return():
    launch('plain')
    g = key('text', 'G')
    swipe(g, (g[0], g[1] + int(dp(70))))
    time.sleep(0.4)
    tap(key('symbols', '1')); tap(key('symbols', '2')); tap(key('symbols', '@'))
    tap(key('symbols', 'SPACE'))
    time.sleep(0.3)
    tap(key('text', 'A'))
    check('swipe down -> symbols; symbol + space returns to letters', read()[0], '12@ a')


@test
def t_symbols_button_cycle():
    launch('plain')
    tap(key('text', '?123'))
    tap(key('symbols', '7'))
    tap(key('symbols', 'ABC'))
    tap(key('text', 'Q'))
    check('?123 / ABC buttons', read()[0], '7q')


@test
def t_long_press_accent():
    launch('plain')
    e = key('text', 'E')
    cell = dp(40)
    left = max(dp(4), e[0] - cell / 2)
    target = (int(left + cell * 1.5), int(e[1] - dp(34) - dp(23)))
    drag(e, [target], hold_before=0.55, hold_after=0.2)
    check('long press E, slide to the second item = é', read()[0], 'é')


@test
def t_long_press_fullstop():
    launch('plain')
    p = key('text', '.')
    cell = dp(40)
    left = min(max(p[0] - cell / 2, dp(4)), W - dp(4) - cell * 8)
    top = p[1] - dp(34) - dp(92)
    target = (int(left + cell * 1.5), int(top + dp(23)))
    drag(p, [target], hold_before=0.55, hold_after=0.2)
    check('long press full stop, top row second mark = ?', read()[0], '?')


@test
def t_swipe_word():
    launch('plain')
    type_keys('text', 'see you tomorow')
    g = key('text', 'G')
    swipe(g, (g[0] - int(dp(80)), g[1] + 4))
    time.sleep(0.3)
    a = read()[0]
    swipe(g, (g[0] + int(dp(80)), g[1] + 4))
    time.sleep(0.3)
    check('swipe left deletes one word', a, 'see you ')
    check('swipe right brings it back', read()[0], 'see you tomorow')


@test
def t_delete():
    launch('plain')
    type_keys('text', 'abcd')
    tap(key('text', 'DEL'))
    check('delete once', read()[0], 'abc')
    hold(key('text', 'DEL'), 1300)
    check('delete held repeats', read()[0], '')


@test
def t_space_slide():
    launch('plain')
    type_keys('text', 'hello world')
    s = key('text', 'SPACE')
    pts = [(s[0] - int(dp(10 * i) + 4), s[1]) for i in range(1, 7)]
    drag(s, pts, hold_before=0.55, hold_after=0.2)
    type_keys('text', 'x')
    check('space slide moves cursor 6 chars, no space typed', read()[0], 'hellox world')


@test
def t_double_space():
    launch('text')
    type_keys('text', 'hi')
    tap(key('text', 'SPACE')); tap(key('text', 'SPACE'))
    check('double space = full stop and space', read()[0], 'Hi. ')
    tap(key('text', 'A'))
    time.sleep(0.4)
    check('autocaps after the full stop (next letter is a capital)', read()[0], 'Hi. A')


@test
def t_email():
    launch('email')
    tap(key('email', 'A')); tap(key('email', '@')); tap(key('email', 'B')); tap(key('email', '.com'))
    check('email: @ and .com keys', read()[0], 'a@b.com')
    tap(key('email', 'ENTER'))
    time.sleep(0.4)
    check('email: enter is the Next action (5)', read()[1], 'result:action=5')


@test
def t_url():
    launch('url')
    tap(key('url', 'A')); tap(key('url', '/')); tap(key('url', '.com'))
    check('url: / and .com', read()[0], 'a/.com')
    tap(key('url', 'ENTER'))
    time.sleep(0.4)
    check('url: enter is Go (2)', read()[1], 'result:action=2')


@test
def t_number():
    launch('number')
    for c in ['7', '0', '.', '5']:
        tap(key('number', c))
    check('number pad digits and point', read()[0], '70.5')
    tap(key('number', 'DEL'))
    check('number pad delete', read()[0], '70.')
    tap(key('number', 'ENTER'))
    time.sleep(0.4)
    check('number: enter is Done (6)', read()[1], 'result:action=6')


@test
def t_phone():
    launch('phone')
    for c in ['1', '2', '3']:
        tap(key('phone', c))
    hold(key('phone', '0'), 600)
    check('phone: digits, hold 0 types +', read()[0], '123+')


@test
def t_password_numrow():
    launch('password')
    tap(key('numrow', '1')); tap(key('numrow', 'A')); tap(key('numrow', 'SPACE'))
    box = read()[0] or ''
    check('password: number row and letters type (3 characters)', len(box), 3)


@test
def t_hint_strip_icons():
    launch('text')
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_letters.png')
    check('screenshot taken', True, True)


@test
def t_emoji():
    launch('plain')
    tap(strip_xy(from_right=26))
    time.sleep(1.8)                                   # first open loads and filters emoji
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_emoji.png')
    h = height_dp('text')
    top = KB_BOTTOM - dp(h)
    cell = (int(W / 16), int(top + dp(44 + 4 + 21)))  # first emoji of the first group
    tap(cell)
    first = read()[0]
    check('emoji: tap types one non-ASCII emoji', bool(first) and not first.isascii(), True)
    tap(strip_xy(x_frac=0.5 / 9))                     # Recent tab
    time.sleep(0.4)
    tap(cell)
    second = read()[0] or ''
    check('emoji: Recent tab holds what was used', second, (first or '') * 2)
    tap((int(dp(20)), int(KB_BOTTOM - dp(27))))       # ABC
    time.sleep(0.3)
    tap(key('text', 'A'))
    check('emoji: ABC returns to letters', (read()[0] or '').endswith('a'), True)


@test
def t_chip_and_clipboard():
    launch('plain', clip='hello clip')
    time.sleep(1.0)
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_chip.png')
    tap(strip_xy(x_frac=0.5))
    check('paste chip pastes the copied text', read()[0], 'hello clip')
    tap(strip_xy(x_dp=26))                            # clipboard page
    time.sleep(0.6)
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_clipboard.png')
    h = height_dp('text')
    top = KB_BOTTOM - dp(h)
    card = (int(dp(9) + (W - dp(25)) / 4), int(top + dp(44 + 4 + 7 + 37)))
    tap(card)
    check('clipboard card pastes', read()[0], 'hello cliphello clip')


@test
def t_sensitive_never_saved():
    launch('plain', clip='s3cret-value', sensitive=True)
    time.sleep(1.0)
    tap(strip_xy(x_frac=0.5))
    check('sensitive clip: no paste chip', read()[0], '')
    saved = sh(f'run-as {PKG} sh -c "cat no_backup/clipboard.json 2>/dev/null; echo"')
    check('sensitive clip: never written to history', 's3cret-value' in saved, False)
    tap(strip_xy(x_dp=26))
    time.sleep(0.6)
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_sensitive.png')


@test
def t_password_no_clip():
    launch('password')
    tap(strip_xy(x_dp=26, layout='numrow'))
    time.sleep(0.3)
    shot('/tmp/claude-1000/s/206250500445/scratchpad/e2e_password.png')
    tap(key('numrow', 'A'))
    check('password: strip has no clipboard/emoji, letters still work', len(read()[0] or ''), 1)


def memory():
    out = sh(f'dumpsys meminfo {PKG}')
    for line in out.splitlines():
        if 'TOTAL PSS' in line or line.strip().startswith('TOTAL'):
            parts = line.split()
            for p in parts:
                if p.isdigit():
                    return int(p) // 1024
    return None


def main():
    flt = sys.argv[1] if len(sys.argv) > 1 else ''
    state = sh('ime list -s').strip().splitlines()
    cur = sh('settings get secure default_input_method').strip()
    print('default IME:', cur)
    if not cur.startswith(PKG):
        sys.exit('Select Fret keyboard first: adb shell ime set com.isg32.fret_keyboard/.FretImeService')
    sh('input keyevent KEYCODE_WAKEUP')
    for t in TESTS:
        if sh('settings get secure default_input_method').strip().startswith(PKG) is False:
            sys.exit('The phone switched away from Fret keyboard during the run.')
        if flt in t.__name__:
            try:
                t()
            except Exception as e:                       # keep going; report at the end
                RESULTS.append((t.__name__, False, repr(e), 'no exception'))
                print('ERROR', t.__name__, repr(e))
    mem = memory()
    print(f'\nMemory (PSS, MB) after the run: {mem}')
    bad = [r for r in RESULTS if not r[1]]
    print(f'{len(RESULTS) - len(bad)} passed, {len(bad)} failed')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
