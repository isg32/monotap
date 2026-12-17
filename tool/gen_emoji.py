#!/usr/bin/env python3
"""Builds assets/emoji/emoji.json from Unicode's emoji-test.txt.
Run: python3 -I tool/gen_emoji.py <path to emoji-test.txt>"""
import json, re, sys

src = sys.argv[1]
TONES = {'\U0001F3FB', '\U0001F3FC', '\U0001F3FD', '\U0001F3FE', '\U0001F3FF'}
GROUPS = {
    'Smileys & Emotion': 0, 'People & Body': 0, 'Animals & Nature': 1,
    'Food & Drink': 2, 'Travel & Places': 3, 'Activities': 4, 'Objects': 5,
    'Symbols': 6, 'Flags': 7,
}
names = ['Smileys and people', 'Animals and nature', 'Food and drink',
         'Travel and places', 'Activity', 'Objects', 'Symbols', 'Flags']
out = [[] for _ in names]
group = None
index = {}  # base -> entry, to attach skin variants
for line in open(src, encoding='utf-8'):
    line = line.rstrip('\n')
    if line.startswith('# group:'):
        group = line.split(':', 1)[1].strip()
        continue
    if not line or line.startswith('#') or group not in GROUPS:
        continue
    m = re.match(r'^([0-9A-F ]+?)\s*;\s*(\S+)\s*#\s*(\S+)\s+E[\d.]+\s+(.*)$', line)
    if not m:
        continue
    cps, status, emoji, name = m.groups()
    if status != 'fully-qualified':
        continue
    tones = [c for c in emoji if c in TONES]
    gi = GROUPS[group]
    if not tones:
        entry = [emoji, []]
        out[gi].append(entry)
        index[name] = entry
    elif len(tones) == 1 and ':' in name:
        base = name.split(':')[0]
        if base in index:
            index[base][1].append(emoji)
json.dump({'groups': [{'name': n, 'emoji': e} for n, e in zip(names, out)]},
          open('assets/emoji/emoji.json', 'w', encoding='utf-8'),
          ensure_ascii=False, separators=(',', ':'))
print([len(e) for e in out], sum(len(x[1]) for e in out for x in e))
