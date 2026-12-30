# The `.mdeb` book format

Version 1.0 (draft, 2026-12-28; pipe tables, 2026-12-30)

An `.mdeb` book is a folder of Markdown files, or the same folder in a
`.zip` archive. It takes the idea of Segmark's folder books but is not
Segmark's format, and does not aim to be: every file is CommonMark
0.31.2 with the one extension nearly every Markdown viewer reads, the
pipe tables of GitHub Flavored Markdown. What else GitHub Flavored
Markdown adds (strikethrough, task lists) is written as HTML, which every
CommonMark viewer passes through; so may a table be. A book must read
correctly in any Markdown viewer, a web host's file browser or a plain
text editor. Software that knows the format adds order, a table of
contents and a cover, but no meaning.

The words MUST, MUST NOT, SHOULD and MAY are used as in RFC 2119.

## 1. Forms

| Form        | Name                | What it is                                      |
| ----------- | ------------------- | ----------------------------------------------- |
| Folder      | `the-book.mdeb/`    | The book's files, as below                      |
| Zip archive | `the-book.mdeb.zip` | The folder's contents in a zip file (section 7) |

A reader MUST read both the same way: the same book, in the same order,
with the same text. Other archives (7z, tar, rar) are not `.mdeb` books.

## 2. Layout

```
the-book.mdeb/
├── metadata.md            required
├── contents.md            optional: the reading order
├── manifest-sha256.txt    optional: every file's checksum (section 8)
├── cover.png              optional: PNG or JPEG (cover.jpg)
├── book/                  required: the text
│   ├── 00_title-page.md
│   ├── 01_preface.md
│   ├── 10_part-one/
│   │   ├── metadata.md    optional: the part's own title and notes
│   │   ├── 10_the-beginning.md
│   │   └── 20_the-road.md
│   ├── 20_part-two/
│   │   └── 10_the-return.md
│   ├── 90_glossary.md
│   └── 99_about-the-author.md
└── media/                 optional: what the text shows or plays
    ├── images/
    ├── audio/
    └── video/
```

- `metadata.md` and `book/` MUST be at the top of the book.
- A folder inside `book/` is a part (or a chapter of sections, or any
  other grouping); folders MAY nest. Each MAY have its own `metadata.md`.
- Files other than `.md` files MUST NOT be in `book/`; pictures, sound
  and video go in `media/`.
- Other files at the top (a `LICENSE.md`, a `README.md`) are allowed and
  are not part of the reading order.

## 3. Names and order

A file or folder in `book/` SHOULD be named `NN_words-of-the-name`:

- `NN` is a number that gives its place. Numbers compare by value, so
  `2_` comes before `10_`. Steps of 10 leave room to add a chapter
  without renaming the others.
- By custom, `00_` to `09_` is front matter (title page, preface,
  contents) and `90_` to `99_` back matter (glossary, index, about).
- The words, lower case, separated by hyphens, are the fallback title:
  `20_the-road.md` is "The road" when the file has no heading.

The reading order is the depth-first walk of `book/`, each folder's
entries sorted by this comparison:

1. Runs of digits compare by numeric value; a shorter run of equal value
   (`7` against `007`) comes first.
2. Other characters compare case-insensitively, by Unicode code point
   after simple case folding.
3. Names that are still equal compare by their exact code points.

A folder is read where it sorts: its `metadata.md`, then its entries.

Names without a number sort among the rest by the same rules, so a
Segmark book with `01A_about.md`, `chapter3.md` or `Z98_epilogue.md`
keeps its order.

Names MUST be valid UTF-8, MUST NOT contain `/`, `\`, a control
character or any of `:*?"<>|`, and MUST NOT differ only by case from
another name in the same folder (they must survive Windows and macOS).

## 4. `contents.md`: the order, when given

When `contents.md` is present, it is the reading order and the sort of
section 3 is not used. It is an ordinary Markdown list of relative links,
so it is also a working table of contents in any viewer:

```markdown
# Contents

- [Title page](book/00_title-page.md)
- [Preface](book/01_preface.md)
- Part one
  - [The beginning](book/10_part-one/10_the-beginning.md)
  - [The road](book/10_part-one/20_the-road.md)
- [Glossary](book/90_glossary.md)
```

- Each link is a chapter, in the order listed. Nesting gives the
  table of contents its levels; an item without a link is a heading for
  the items under it.
- A link MUST point to a `.md` file inside `book/`. A file listed twice
  is read once, at its first place.
- Files in `book/` that are not listed are not part of the reading order.
  A reader SHOULD say so, since it is usually a mistake.

## 5. `metadata.md`

A heading and one table of two columns, `Field` and `Value`, a row to
a line; a pipe table, as here, unless the book was written with an HTML
one:

```markdown
# Metadata

| Field      | Value                                         |
| ---------- | --------------------------------------------- |
| Format     | mdeb 1.0                                      |
| Identifier | urn:uuid:6f1c2a4e-8b7d-4e21-9c3a-0d5e7f9a1b2c |
| Title      | The Road Home                                 |
| Author     | A. N. Author                                  |
| Language   | en                                            |
| Date       | 2026-12-28                                    |
| Licence    | CC BY 4.0                                     |
| Publisher  | Encephalon Systems                            |
| Subject    | Fiction                                       |
| Series     | The Long Roads; 2                             |
| Version    | 1.0                                           |
```

- The table is the first table in the file: a pipe table, or an HTML
  `<table>` (as books written before pipe tables have it). A reader MUST
  read both. A cell holds plain text: a pipe in a value is written `\|`;
  the character references `&amp;`, `&lt;` and `&gt;` are read; any
  Markdown or tag in a cell is a mistake a reader SHOULD report.
- `Format`, `Identifier` and `Title` are REQUIRED at the top. Every
  other field is optional.
- `Format` names the format and the version of this document the book
  follows: `mdeb 1.0`. A reader MUST refuse a major version it does not
  know and SHOULD read a newer minor version as best it can. It is also
  how format-identification tools (DROID, PRONOM) recognise a book.
- `Identifier` is a URI that names this book and no other, and stays
  the same across its versions: `urn:isbn:` for a book with an ISBN,
  otherwise `urn:uuid:` with a random (version 4) UUID made once, when
  the book is begun.
- `Language` is a BCP 47 tag (`en`, `en-GB`, `la`). `Date` is
  `YYYY-MM-DD` (ISO 8601).
- A field may be given more than once (several `Author` rows), in order.
- Field names are matched without case. Unknown fields MUST be kept and
  MAY be shown; a reader MUST NOT reject a book for them.
- Text outside the table (a description, notes) is part of the
  metadata and SHOULD be shown with it.

Each field is a Dublin Core term (ISO 15836, DCMI Metadata Terms), so a
library catalogue can take a book's metadata as it is:

| Field       | Dublin Core           | Notes                                                  |
| ----------- | --------------------- | ------------------------------------------------------ |
| Format      | `dcterms:conformsTo`  | `mdeb 1.0`                                             |
| Identifier  | `dcterms:identifier`  |                                                        |
| Title       | `dcterms:title`       |                                                        |
| Author      | `dcterms:creator`     | one row for each                                       |
| Contributor | `dcterms:contributor` | an editor, a translator, an illustrator                |
| Language    | `dcterms:language`    |                                                        |
| Date        | `dcterms:date`        | of this version                                        |
| Created     | `dcterms:created`     | of the first                                           |
| Licence     | `dcterms:license`     |                                                        |
| Rights      | `dcterms:rights`      | a statement, where a licence is not enough             |
| Publisher   | `dcterms:publisher`   |                                                        |
| Subject     | `dcterms:subject`     | one row for each                                       |
| Description | `dcterms:description` | a short summary; a longer one goes under the table     |
| Source      | `dcterms:source`      | what the book was made from                            |
| Series      | `dcterms:isPartOf`    | the series' name, then `;` and the book's number in it |
| Version     | `dcterms:hasVersion`  |                                                        |

A field not in this table is the book's own and has no Dublin Core term.

YAML front matter (`---` … `---`) MUST NOT be used, in `metadata.md` or
anywhere else: it is not CommonMark, and a plain viewer shows it as a
horizontal rule and stray text.

A folder's own `metadata.md` uses the same table, usually with only a
`Title`.

## 6. The text

- Every `.md` file MUST be UTF-8, without a byte-order mark, with LF or
  CRLF line endings, and SHOULD end with a newline.
- The Markdown is CommonMark 0.31.2 and the pipe tables of GitHub
  Flavored Markdown (its spec, 0.29, section 4.10). Nothing else: no
  `~~strikethrough~~`, no `==highlight==` and no other Segmark extension.
- A table SHOULD be a pipe table:

  ```markdown
  | Planet  | Moons | Distance (AU) |
  | :------ | :---: | ------------: |
  | Earth   | 1     | 1.00          |
  ```

  A colon in the delimiter row aligns a column (left, centre, right), a
  cell holds inline Markdown, and a pipe in a cell is written `\|`. A
  table a pipe table cannot write (a cell of several paragraphs, or a
  list) MAY be HTML, and an HTML table stays a table: a reader MUST draw
  both.
- What these cannot write is written as HTML, which a plain viewer
  still shows sensibly. A reader SHOULD draw at least these tags:
  `<table>`, `<thead>`, `<tbody>`, `<tr>`, `<th>`, `<td>` for HTML tables;
  `<s>` for strikethrough (text no longer accurate, left to be seen),
  and `<del>` and `<ins>` for text deleted or inserted in an edit;
  `<mark>` for highlight; `<u>`, `<sub>`,
  `<sup>`, `<br>`; `<input type="checkbox" disabled>` (with `checked`
  or not) for a task in a list. A reader MUST NOT run scripts, and
  SHOULD show HTML it does not draw as text.
- Inside an HTML table's cell, emphasis and links are HTML too (`<em>`,
  `<strong>`, `<a href="…">`): CommonMark does not read Markdown inside
  an HTML block. A pipe table's cells are Markdown.
- A chapter's title is its first level-one heading (`#`), or the name
  of section 3 when it has none.
- Links between chapters and to media are relative to the file they are
  in: `[the road](../10_part-one/20_the-road.md)`,
  `![The river](../../media/images/river.png)`. A link MUST NOT leave the
  book: no absolute paths and no `..` above the book's top.
- Pictures SHOULD be PNG or JPEG. Sound and video MAY be any common
  format; a reader that cannot play one shows its link.
- Every picture MUST have alt text that says what it shows, for readers
  who cannot see it: `![A stone viaduct crossing a green valley](…)`. A
  picture that is only decoration has an empty alt (`![](…)`) and
  nothing else may. Sound and video SHOULD have a transcript in the text
  or linked beside them.

## 7. The zip archive

`.mdeb.zip` holds the book's files. `metadata.md` SHOULD be at the
archive's root; a reader MUST also accept one top-level folder holding
everything (what compressing a folder usually makes).

- Entries are stored or compressed with Deflate. ZIP64 is allowed, for
  books past 4 GiB. Encryption, and every other method (Deflate64, bzip2,
  LZMA, zstd and the rest), MUST be refused.
- Names are UTF-8, with the zip's UTF-8 flag set.

A zip file is untrusted input. A reader:

- MUST refuse an entry whose name is absolute, contains `..`, a
  backslash or a drive letter, or is not valid UTF-8;
- MUST refuse links (symbolic or hard) and device files;
- MUST refuse a book whose entries' unpacked size or number passes its
  stated limits (a reader SHOULD allow at least 4 GiB and 65 536 entries),
  and SHOULD refuse an entry whose stated size does not match what it
  unpacks to;
- MUST check every entry's CRC-32;
- SHOULD read entries straight from the archive and MUST NOT write them
  anywhere outside its own control.

## 8. Fixity: `manifest-sha256.txt`

A book kept for the long term SHOULD carry a manifest of checksums, as a
BagIt bag does (RFC 8493), so that a copy can be checked decades later:

```
3b5d0f1e…a9c4  metadata.md
9e107d9d…2b1f  book/10_part-one/10_the-beginning.md
e3b0c442…b855  media/images/river.png
```

- One line for each file of the book but the manifest itself: the
  file's SHA-256 in lower-case hexadecimal, two spaces, and its path
  from the book's top, with `/` between folders. Lines are sorted by
  path (by code point) and end with LF.
- This is the form `sha256sum` writes and `sha256sum -c` checks, so no
  special software is needed to verify a book.
- A reader that finds the manifest SHOULD check it and MUST say when a
  file is missing, extra or different, without refusing to show the book.

## 9. A smallest book

```
hello.mdeb/
├── metadata.md     | Field | Value |  …  Format, Identifier, Title
└── book/
    └── 10_hello.md      # Hello  …
```

## 10. How it differs from Segmark's `.mdeb`

This format is not compatible with Segmark's and is not meant to be. The
differences, for anyone moving a book across:

- CommonMark and GFM's pipe tables only, GFM's other features written as
  HTML: Segmark's own Markdown extensions are not used.
- `metadata.md` is a table of Dublin Core fields, never front matter, and
  names its format version and an identifier.
- `contents.md`, when present, gives the order.
- The text is in `book/` (Segmark also accepted `content/`, `chapters/`
  and `manuscript/`); media are in `media/`.
- The order rules are stated once (section 3) instead of found by
  patterns.
- The zip form is part of the format, with its safety rules; a book may
  carry a checksum manifest; pictures need alt text.
