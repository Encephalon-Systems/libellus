#!/usr/bin/env python3
"""tests/spec/tables.dat: pipe tables, in the form of cases.dat.

First the 8 table examples of the GitHub Flavored Markdown Spec 0.29
(tests/spec/gfm_tables.txt, taken from it unchanged); then cases made here
(a fixed list and a seeded random mix: cells with escapes, code spans,
emphasis, links; rows short and long; tables in quotes and lists; every
kind of block after one), each with the HTML that cmark-gfm, GitHub's own
implementation, gives with its table extension alone. Needs the cmarkgfm
package (pip install cmarkgfm), only to write the file; the tests read it.

    python3 tools/table_cases.py      (from the crate's folder)
"""
import random
import cmarkgfm
from cmarkgfm.cmark import Options


def ref(md):
    return cmarkgfm.cmark.markdown_to_html_with_extensions(
        md, options=Options.CMARK_OPT_UNSAFE, extensions=['table'])


def spec_examples():
    fence = '`' * 32
    lines = open('tests/spec/gfm_tables.txt', encoding='utf-8').read().split('\n')
    out, i = [], 0
    while i < len(lines):
        if lines[i] == fence + ' example table':
            j = lines.index('.', i + 1)
            k = lines.index(fence, j + 1)
            md = '\n'.join(lines[i + 1:j]) + '\n'
            html = '\n'.join(lines[j + 1:k]) + '\n'
            out.append((md.replace('→', '\t'), html.replace('→', '\t')))
            i = k
        i += 1
    return out


FIXED = [
    '| a | b |\n| - | :-: |\n| c | d |\n',
    '| a |\n---\n',
    'a\n|---\n',
    'a\n:-\n',
    'a\n-:\n',
    'a\n:-:\n',
    'a\n    |-|\n',
    'x\n| a | b |\n| --- | --- |\nc\n\nd\n',
    '| a | b |\n| --- |\n',
    '> | a |\n> | - |\nbar\n',
    '> | a |\n| - |\n',
    '| a |\n| - |\n    b\n',
    '| a |\n| - |\n---\n',
    '| a |\n| - |\n<div>\n',
    '| a |\n| - |\n<span>\n',
    '| a |\n| - |\n|\n',
    'x \\\\| y | z\n-|-\n',
    '| `a\\|b` | c\n-|-\n',
    '| a |\n| - |\n- b\n',
    '| a |\n| - |\n1. b\n',
    '| a |\n| - |\n2) b\n',
    'a\n- | -\n',
    '   | a |\n   | - |\n   | b |\n',
    '- | a |\n  | - |\n  | b |\n',
    '- | a |\n  | - |\n| b |\n',
    '| a |\n| - |\n| b | c | d |\n',
    '| a | b | c |\n|-|-|-|\n| x |\n',
    '|a|b|\n|-|-|\n|||\n',
    '| a |\n| - |\n\n| b |\n',
    '| a |\n|:-:|\n| `x` **y** [z](u) |\n',
    '[r]: /u\n| a |\n| - |\n| [r] |\n',
    '| a |\n| - |\n| [r] |\n\n[r]: /u\n',
    '| ![i](p.png) |\n| - |\n',
    '| a\tb |\n| - |\n',
    '|\ta\t|\n|\t-\t|\n',
    '| a |\r\n| - |\r\n| b |\r\n',
    '| a |\n| - |',
    '| a |\n| -- |\n| b',
    '# h\n| a |\n| - |\n',
    '| a |\n| - |\n# h\n',
    '| a |\n| - |\n```\ncode\n```\n',
    '| a |\n| - |\n> q\n',
    '| a |\n| - |\nb\n> q\n',
    '| -- |\n| -- |\n',
    '| a | b |\n|---|:--|\n',
    '| a |\n| :--: |\n| b |\n',
    '| a |\n| :- -: |\n',
    '| a |\n| - - |\n',
    '| a |\n| ::- |\n',
    '| a |\n|---|---|\n',
    '| a |\n| \\- |\n',
    'a | b\n--|--\nc | d\n',
    '| a \\| b |\n|-|\n',
    '| \\\\ |\n|-|\n',
    '| a\\\\\\| |\n|-|\n',
    '| <b>x</b> |\n|-|\n',
    '| &amp; &#124; |\n|-|\n',
    '| a |  \n| - |  \n| b |  \n',
    '| *a | b* |\n|-|-|\n',
    '| [a | b](u) |\n|-|-|\n',
    '| `a | b` |\n|-|-|\n',
    '| a  \n| - |\n',
    'p\nq\n| a |\n| - |\n| b |\n',
    '> p\n> | a |\n> | - |\n',
    '* x\n\n  | a |\n  | - |\n  | b |\n',
    '1. | a |\n   | - |\n   | b |\n2. c\n',
    '| a |\n| - |\n| b |\n    c\n',
    '| a |\n| - |\n***\n',
    '| a |\n| - |\n===\n',
    '| a |\n| - |\n<!-- c -->\n',
    '| a |\n| - |\n| <!-- c --> |\n',
    '| a |\n| - |\n| b |\n| c\nd |\n',
]

POOL = ['a', 'foo bar', '`x|y`', '`a\\|b`', '*em*', '**b**', '[l](u)', '\\|', 'x\\\\|y', '', ' ', '<span>',
        '&amp;', '![i](p)', 'k \\| m', '`code`', '_u_', 'a  b', '\\*', '<http://x.org>', 'é', '1. x', '- y',
        '# z', '> w', ':-', '---']
DELIMS = ['-', '---', ':-', '-:', ':-:', ' - ', ' :--: ', '-- ']
AFTER = ['', '\n', '# h\n', '---\n', '> q\n', '- l\n', '    code\n', 'text\n', '|\n', '<div>\n', '```\nc\n```\n',
         '1. n\n', '| more | row |\n', 'x | y | z | w\n']
PREFIX = ['', '', '', '> ', '- ', '  ', '1. ']


def row(cells, lead, trail):
    return ('|' if lead else '') + '|'.join(cells) + ('|' if trail else '')


def random_case(rng):
    n = rng.randint(1, 4)
    lead, trail = rng.random() < 0.7, rng.random() < 0.7
    header = [rng.choice(POOL) or 'h' for _ in range(n)]
    m = n if rng.random() < 0.9 else rng.randint(1, 5)
    delim = [rng.choice(DELIMS) for _ in range(m)]
    lines = []
    if rng.random() < 0.2:
        lines.append('before')
    lines.append(row(header, lead, trail))
    lines.append(row(delim, rng.random() < 0.6, rng.random() < 0.6))
    for _ in range(rng.randint(0, 4)):
        k = rng.randint(0, n + 2)
        lines.append(row([rng.choice(POOL) for _ in range(k)], rng.random() < 0.7, rng.random() < 0.7))
    p = rng.choice(PREFIX)
    cont = ' ' * len(p) if p and p[0] != '>' else p
    text = ''.join((p if i == 0 else cont) + l + '\n' for i, l in enumerate(lines))
    return text + rng.choice(AFTER)


# Where Libellus departs from cmark-gfm on purpose. A link reference
# definition just above a table: cmark-gfm reads the table's header from the
# whole paragraph and then leaves the definition as text, unused; CommonMark
# says the definition is one, and Libellus keeps it so.
DIFFERENT = {
    '[r]: /u\n| a |\n| - |\n| [r] |\n':
        '<table>\n<thead>\n<tr>\n<th>a</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n'
        '<td><a href="/u">r</a></td>\n</tr>\n</tbody>\n</table>\n',
}


def main():
    cases = [(md, html, 'GFM tables') for md, html in spec_examples()]
    assert len(cases) == 8, len(cases)
    for md in FIXED:
        if md in DIFFERENT:
            cases.append((md, DIFFERENT[md], 'Unlike cmark-gfm'))
        else:
            cases.append((md, ref(md), 'Table edges'))
    rng = random.Random(20261230)
    seen = set(md for md, _, _ in cases)
    while len(cases) < 8 + len(FIXED) + 1500:
        md = random_case(rng)
        if md not in seen:
            seen.add(md)
            cases.append((md, ref(md), 'Tables, mixed'))
    with open('tests/spec/tables.dat', 'wb') as f:
        for n, (md, html, section) in enumerate(cases, 1):
            m, h = md.encode(), html.encode()
            f.write(f"{n}\t{section}\t{len(m)}\t{len(h)}\n".encode() + m + h + b'\n')
    tables = sum('<table>' in h for _, h, _ in cases)
    print(len(cases), 'cases,', tables, 'with a table')


main()
