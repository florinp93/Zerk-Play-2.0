import json
import re
import sys
from html.parser import HTMLParser
from pathlib import Path

BLOCKS = {'h1', 'h2', 'h3', 'p', 'li'}


class Policy(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth = 0
        self.inside = False
        self.skip = 0
        self.block = None
        self.text = []
        self.table = None
        self.row = None
        self.out = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == 'main':
            self.inside = True
        if not self.inside:
            return
        if tag == 'p' and 'crumbs' in (a.get('class') or ''):
            self.skip += 1
            return
        if tag == 'table':
            self.table = []
        elif tag == 'tr' and self.table is not None:
            self.row = []
        elif tag in ('td', 'th') and self.row is not None:
            self.text = []
        elif tag in BLOCKS and self.table is None:
            self.block = tag
            self.text = []
        elif tag == 'br':
            self.text.append(' ')

    def handle_endtag(self, tag):
        if tag == 'main':
            self.inside = False
        if not self.inside:
            return
        if tag == 'p' and self.skip:
            self.skip -= 1
            return
        if tag in ('td', 'th') and self.row is not None:
            self.row.append(clean(self.text))
        elif tag == 'tr' and self.row is not None:
            self.table.append(self.row)
            self.row = None
        elif tag == 'table' and self.table is not None:
            self.out.append({'t': 'table', 'rows': self.table})
            self.table = None
        elif tag == self.block:
            text = clean(self.text)
            if text:
                self.out.append({'t': self.block, 'text': text})
            self.block = None

    def handle_data(self, data):
        if self.inside and not self.skip:
            self.text.append(data)


def clean(parts):
    return re.sub(r'\s+', ' ', ''.join(parts)).strip()


site = Path(sys.argv[1])
out = Path(__file__).resolve().parent.parent / 'web' / 'privacy'
for lang, page in (('en', site / 'privacy' / 'index.html'), ('ro', site / 'ro' / 'privacy' / 'index.html')):
    parser = Policy()
    parser.feed(page.read_text(encoding='utf-8'))
    (out / f'{lang}.json').write_text(json.dumps(parser.out, ensure_ascii=False, indent=0), encoding='utf-8')
    print(lang, len(parser.out), 'blocks', sum(b['t'] == 'table' for b in parser.out), 'tables')
