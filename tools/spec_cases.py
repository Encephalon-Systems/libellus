#!/usr/bin/env python3
"""tests/spec/spec.json (CommonMark 0.31.2) to tests/spec/cases.dat, which
the Ada tests read without a JSON parser. Each case:

    <example> TAB <section> TAB <bytes of Markdown> TAB <bytes of HTML> LF
    <Markdown><HTML> LF

    python3 tools/spec_cases.py      (from the crate's folder)
"""
import json
cases = json.load(open('tests/spec/spec.json', encoding='utf-8'))
with open('tests/spec/cases.dat', 'wb') as f:
    for c in cases:
        md, html = c['markdown'].encode(), c['html'].encode()
        f.write(f"{c['example']}\t{c['section']}\t{len(md)}\t{len(html)}\n".encode() + md + html + b'\n')
print(len(cases), 'cases')
