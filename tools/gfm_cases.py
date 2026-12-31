#!/usr/bin/env python3
"""tests/spec/gfm.dat: GitHub Flavored Markdown's inline extensions, in the
form of cases.dat.

First the examples of the GFM Spec 0.29's sections on strikethrough and
task list items (tests/spec/gfm_strikethrough.txt and gfm_tasklists.txt,
taken from it unchanged); then cases made
here (a fixed list of edges, and two seeded random mixes of tildes with
emphasis, code spans, links, escapes, punctuation and line breaks, the
second dense in tildes), each with the HTML
that cmark-gfm, GitHub's own implementation, gives with its strikethrough
and tasklist extensions, except where Libellus departs from it on purpose
(DIFFERENT, below). Needs the cmarkgfm package (pip install cmarkgfm), only to
write the file; the tests read it.

    python3 tools/gfm_cases.py      (from the crate's folder)
"""
import random
import cmarkgfm
from cmarkgfm.cmark import Options

EXTENSIONS = ['strikethrough', 'tasklist']


def ref(md):
    return cmarkgfm.cmark.markdown_to_html_with_extensions(
        md, options=Options.CMARK_OPT_UNSAFE, extensions=EXTENSIONS)


def spec_examples(name, kind):
    fence = '`' * 32
    lines = open('tests/spec/' + name, encoding='utf-8').read().split('\n')
    out, i = [], 0
    while i < len(lines):
        if lines[i] == fence + ' example ' + kind:
            j = lines.index('.', i + 1)
            k = lines.index(fence, j + 1)
            md = '\n'.join(lines[i + 1:j]) + '\n'
            html = '\n'.join(lines[j + 1:k]) + '\n'
            out.append((md.replace('→', '\t'), html.replace('→', '\t')))
            i = k
        i += 1
    return out


STRIKE_FIXED = [
    '~a~\n', '~~a~~\n', '~~~a~~~\n', '~~a~\n', '~a~~\n', '~~ a~~\n', '~~a ~~\n', '~~~~\n', '~~\n', '~\n',
    'a~~b~~c\n', 'a ~~b~~ c\n', '~~a~~~~b~~\n', '~~a~~b~~c~~\n', '~~*a*~~\n', '*~~a~~*\n', '**~a~**\n',
    '~~**a~~**\n', '**~~a**~~\n', '~~a *b~~ c*\n', '~~`a~~`~~\n', '`~~a~~`\n', '\\~~a~~\n', '~~a\\~~\n',
    '~~[a](u)~~\n', '[~~a](u)~~\n', '~~a\nb~~\n', '~~a  \nb~~\n', '# ~~h~~\n', '> ~~q~~\n', '- ~~l~~\n',
    '~~a~~.\n', '(~~a~~)\n', '"~~a~~"\n', '~~"a"~~\n', 'x~~"a"~~y\n', '~~é~~\n', 'é~~é~~é\n', '~~a~~é\n',
    '~a~~b~~c~\n', '~~a~b~~\n', '~a~~b~\n', '~~ ~~\n', '~ ~\n', 'a~\n', '~a\n', '~~~\n', '~~~~a~~~~\n',
    '~~a~~ ~~b~~\n', '_~~a~~_\n', '__~~a~~__\n', '~~_a_~~\n', '~~a_~~_\n', '***~~a~~***\n', '~~<b>a</b>~~\n',
    '<del>~~a~~</del>\n', '~~&amp;~~\n', '~~![i](p)~~\n', '![~~i~~](p)\n', '~~a\n\nb~~\n', 'a~~~b~~~c\n',
    '~~a ~b~ c~~\n', '~a ~~b~~ c~\n', '~~a~~~\n', '~~~a~~\n', '1~~2~~3~~4\n', '~~a\tb~~\n', '~~*~~*\n',
    '*~~*~~\n', '~~a**~~**\n', '**a~~**~~\n',
]

POOL = ['a', 'b c', '~', '~~', '~~~', '*', '**', '_', '__', '`x`', '`~~`', '[l](u)', '[', ']', '\\~', 'é',
        '.', '(', ')', '"', ' ', '  ', '\n', '!', '&amp;', '<b>', '</b>', 'x~y', '1', ',']


TILDES = ['~', '~~', '~~', '~~~', 'a', 'b c', '*', '_', '**', '`x`', '[l](u)', '.', '"', ' ', '\n', 'é', '\\~']


def random_case(rng, pool=POOL):
    n = rng.randint(1, 9)
    text = ''.join(rng.choice(pool) for _ in range(n))
    if rng.random() < 0.1:
        text = rng.choice(['# ', '> ', '- ', '1. ']) + text
    return text.strip('\n') + '\n'


TASK_FIXED = [
    '- [ ] a\n', '- [x] a\n', '- [X] a\n', '* [ ] a\n', '+ [x] a\n', '1. [ ] a\n', '10) [x] a\n',
    '- [ ]\n', '- [ ]a\n', '- [  ] a\n', '- [] a\n', '- [a] a\n', '- [\t] a\n', '- [ ]\tb\n', '- [ ] \n',
    '- [ ]  \n', '- [ ]  a\n', '-  [ ] a\n', '-    [ ] a\n', '-     [ ] a\n', ' - [ ] a\n', '-\t[ ] a\n',
    '- [ ]\x0b a\n', '- [ ]\x0c a\n', '- [ ] # h\n', '- [ ] > q\n', '- [ ] - x\n', '- [ ] ```\n',
    '- [ ] <div>\n', '- [ ]    code\n', '- [ ] ---\n', '- [ ] *a*\n', '- [ ] a\n- b\n', '- [ ] a\n\n  b\n',
    '- [ ] a\n\n- [x] b\n', '- [ ] a\n  b\n', '- [ ] \n  b\n', '- [ ]\n  b\n', '- [ ] a  \n',
    '- a\n  - [ ] b\n', '- [x] a\n  - [ ] b\n  - [x] c\n- [ ] d\n', '- [ ] a\n---\n', '[ ] a\n',
    '- [ ] [r]: /u\n', '- [ ] a\n\n      code\n', '- [ ] ~~a~~\n', '- [x] **a** `b`\n',
    '- [ ] a\n\n  [x] b\n', '- [ ] a\r\n- [x] b\r\n', '- [ ] [l](u)\n', '- [ ] ![i](p)\n',
    '- [ ]\n- [x]\n', '- [ ] a\nlazy\n', '* [ ] a\n- [ ] b\n', '1. [ ] a\n2. [x] b\n',
    # The marker is taken before the paragraph opens: with only spaces after
    # it no paragraph is open, so the next line is not lazy, and a setext
    # underline makes a heading of what follows the marker.
    '- [ ] \na\n', '- [ ]\t\na\n', '- [ ] \n\n  b\n', '- [ ] \n  b\n', '- [ ] \n- b\n',
    '- [ ]  \n    b\n', '- [ ] \n\n- b\n', '- [ ] a\n  ---\n', '- [ ] a\n  ===\n',
    '- [ ] a\n  b\n  ---\n', '- [ ] \n  ---\n', '- [ ] \n      code\n', '- [ ] # h\n  ---\n',
    '- [ ] \n  - x\n', '- [ ] \n  [x] b\n', '- [x] a\n  - \n', '- [ ] [r]: /u\n  ---\n',
]

# A type 7 HTML block may begin on a line that would be lazy, as cmark has it
# (commonmark.js keeps the line in the paragraph); and other block edges.
LAZY_FIXED = [
    '- a\n<b>\n', '> a\n<b>\n', '> a\n</b>\n', '> > a\n> <b>\n', '- > a\n<b>\n', '- a\n  > b\n<b>\n',
    '> a\n<b>x\n', '- a\n  <b>\n', 'a\n<b>\n', '> a\n<div>\n', '- [ ] a\n<b>\n', '- [] a\n<b>\n',
    # After a paragraph of definitions alone, an underline is its text.
    '[r]: /u\n---\n', '[r]: /u\n===\n', '> [r]: /u\n> ---\n', '- [r]: /u\n  ---\n', '[r]: /u\n--- \n',
]

# Where Libellus departs from cmark-gfm on purpose, with what the GFM spec
# gives. cmark-gfm ticks a box when "[x]" is anywhere on the item's line,
# and finds a marker only when its item's marker starts the line; the spec
# says the marker alone decides, and that a task item is any list item whose
# first paragraph begins with one.
DIFFERENT = {
    '- [ ] see [x]\n':
        '<ul>\n<li><input type="checkbox" disabled="" /> see [x]</li>\n</ul>\n',
    '- [ ] a [X] b\n':
        '<ul>\n<li><input type="checkbox" disabled="" /> a [X] b</li>\n</ul>\n',
    '> - [ ] a\n':
        '<blockquote>\n<ul>\n<li><input type="checkbox" disabled="" /> a</li>\n</ul>\n</blockquote>\n',
    '> - [x] a\n> - [ ] b\n':
        '<blockquote>\n<ul>\n<li><input type="checkbox" checked="" disabled="" /> a</li>\n'
        '<li><input type="checkbox" disabled="" /> b</li>\n</ul>\n</blockquote>\n',
    '1. - [ ] a\n':
        '<ol>\n<li>\n<ul>\n<li><input type="checkbox" disabled="" /> a</li>\n</ul>\n</li>\n</ol>\n',
    '-\n  [ ] a\n':
        '<ul>\n<li><input type="checkbox" disabled="" /> a</li>\n</ul>\n',
}

ITEM_MARKS = ['- ', '* ', '1. ', '2) ', ' - ', '-  ', '-   ']
TASK_MARKS = ['[ ] ', '[x] ', '[X] ', '[ ]\t', '[ ]', '[  ] ', '[] ', '[a] ', '', '', '[ ]  ']
CONTENT = ['a', 'b c', '*e*', '`c`', '# h', '> q', '---', '[l](u)', '~~s~~', '- x', '1. y', '', 'é', '<b>',
           '  ', '\\[ ]']


def task_case(rng):
    lines = []
    for _ in range(rng.randint(1, 4)):
        lines.append(rng.choice(ITEM_MARKS) + rng.choice(TASK_MARKS) + rng.choice(CONTENT))
        r = rng.random()
        if r < 0.15:
            lines.append('')
        elif r < 0.3:
            lines.append('  ' + rng.choice(['- ', '- [ ] ', '- [x] ', '']) + rng.choice(CONTENT))
        elif r < 0.35:
            lines.append(rng.choice(CONTENT))
    return '\n'.join(lines) + '\n'


def main():
    cases = [(md, html, 'GFM strikethrough') for md, html in spec_examples('gfm_strikethrough.txt', 'strikethrough')]
    assert len(cases) == 2, len(cases)
    # The spec writes these examples' HTML normalised (its attributes in
    # order); cmark-gfm's own is the one to match.
    tasks = [(md, ref(md), 'GFM task lists') for md, _ in spec_examples('gfm_tasklists.txt', 'disabled')]
    assert len(tasks) == 2, len(tasks)
    cases += tasks
    seen = set(md for md, _, _ in cases)
    for md in STRIKE_FIXED:
        if md not in seen:
            seen.add(md)
            cases.append((md, ref(md), 'Strikethrough edges'))
    rng = random.Random(20261231)
    target = len(cases) + 2000
    while len(cases) < target:
        md = random_case(rng)
        if md not in seen and md.strip():
            seen.add(md)
            cases.append((md, ref(md), 'Strikethrough, mixed'))
    target = len(cases) + 3000
    while len(cases) < target:
        md = random_case(rng, TILDES)
        if md not in seen and md.strip():
            seen.add(md)
            cases.append((md, ref(md), 'Strikethrough, dense'))
    for md in TASK_FIXED:
        if md not in seen:
            seen.add(md)
            cases.append((md, ref(md), 'Task list edges'))
    for md in LAZY_FIXED:
        if md not in seen:
            seen.add(md)
            cases.append((md, ref(md), 'Block edges'))
    for md, html in DIFFERENT.items():
        assert md not in seen
        seen.add(md)
        assert ref(md) != html, md   # each is a true difference
        cases.append((md, html, 'Unlike cmark-gfm'))
    target = len(cases) + 3000
    while len(cases) < target:
        md = task_case(rng)
        if md not in seen and md.strip():
            seen.add(md)
            cases.append((md, ref(md), 'Task lists, mixed'))
    with open('tests/spec/gfm.dat', 'wb') as f:
        for n, (md, html, section) in enumerate(cases, 1):
            m, h = md.encode(), html.encode()
            f.write(f"{n}\t{section}\t{len(m)}\t{len(h)}\n".encode() + m + h + b'\n')
    print(len(cases), 'cases,', sum('<del>' in h for _, h, _ in cases), 'with a strikethrough,',
          sum('checkbox' in h for _, h, _ in cases), 'with a task')


main()
