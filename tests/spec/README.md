# The CommonMark spec's examples

`spec.json` is the list of examples from the CommonMark Spec, version
0.31.2, by John MacFarlane, as published at
<https://spec.commonmark.org/0.31.2/spec.json> (SHA-256
`d431b29d97b6f73e69d547109cf5081578fac931e72afe95639ebe766c1b2a20`). It is
licensed under the Creative Commons license CC BY-SA 4.0
(<https://creativecommons.org/licenses/by-sa/4.0/>), not under Libellus's
MIT licence. It is unchanged.

`cases.dat` is the same examples in a form the Ada tests read without a
JSON parser, written by `tools/spec_cases.py`; it is a derivative of
`spec.json` under the same licence.

`gfm_tables.txt` is the section "Tables (extension)" of the GitHub
Flavored Markdown Spec, version 0.29 (2019-04-06), by GitHub, Inc., as
published in <https://github.com/github/cmark-gfm> at `test/spec.txt`
(SHA-256 of that file
`7d8e5814befec287ac116786d81ff14e0adc9b13295b4494649e995408fd871c`),
taken unchanged. It is licensed under CC BY-SA 4.0 too.

`tables.dat` is its 8 examples, then cases written for Libellus with the
HTML that cmark-gfm gives them (`tools/table_cases.py`); under the same
licence, as a derivative.
