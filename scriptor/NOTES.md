# Scriptor: design notes

Decisions about Scriptor, the Markdown editor built on Libellus. Newest
first.

## Reliability: toward Platinum (2026-12-30)

The owner: crash proof and reliable, after the GFM work, and "prove
Libellus, Scriptor and Lector to Platinum if you can". Platinum (full
functional correctness) is reached where there is a formal specification
to prove against; elsewhere the aim is the highest level that means
something:

| Part | Aim | Proved against |
|---|---|---|
| Scriptor.Texts, Scriptor.Undo_Logs | Platinum | undo then redo gives back the exact text and cursor; a change does exactly what it says |
| Scriptor.Buffers (editing, find, replace) | Platinum for each operation | a contract stating the text after it (find: the match is the first counted one after the cursor; replace all: every counted match replaced, nothing else) |
| Libellus's safety (renderer, Markup, links) | Gold | raw HTML outside the safe set is always escaped; no `javascript:`, `vbscript:`, `file:` or non-picture `data:` link survives; output is valid UTF-8 |
| Libellus's reader (blocks, inlines) | Silver, plus termination and Gold invariants | CommonMark is a prose spec with examples, not a formal one: the 650+ spec examples stay its test, and the proof shows no crash, no hang, bounded memory and well-formed trees |
| Lector's and Scriptor's layout (Lector.Pages) | Silver, plus termination | no crash and no hang on any document |
| Windows, files, fonts, the event loop | outside SPARK, kept thin | one top-level handler that keeps the work; autosave and recovery |

For every proved unit: no recursion (stack measured with -fstack-usage),
every allocation bounded, loop variants so every loop ends. Then
GNATcoverage on the tests and coverage-guided fuzzing of the reader.

## Two modes, CommonMark and GFM (2026-12-30)

The owner's decision: "let's compete with Typora ... I am willing to add
more GFM features. And if we add GFM features, then we need to provide two
modes; CommonMark and GFM. If running CommonMark mode, GFM features
generate as HTML." Then, asked: GFM is the default; the mode is guessed and
then remembered; switching changes only new edits.

- **GFM mode** (the default for a new document) writes GFM syntax: pipe
  tables, `~~strike~~`, task list items `- [ ]` / `- [x]`, and bare web
  addresses as GitHub's extended autolinks.
- **CommonMark mode** writes the same features as the HTML a CommonMark
  reader keeps (`<table>`, `<del>`/`<s>`, a disabled checkbox, `<https://…>`),
  as the 2026-12-28 entry below laid out. Underline and highlight are HTML
  in both modes; GFM has no mark for them.
- **The mode is guessed on opening, then remembered.** GFM syntax in the
  document means GFM; GFM features written only as HTML mean CommonMark; a
  document with neither takes the default. Once chosen (or changed by
  hand) Scriptor remembers it for that file, outside the Markdown, so the
  document carries no marker.
- **Switching rewrites nothing.** Text already written keeps its form;
  what is typed or inserted afterwards uses the new mode. A document may
  therefore hold both forms, and both are always read and drawn: Libellus
  reads GFM syntax and the safe HTML set in either mode.
- Nothing here changes Libellus's safety: raw HTML outside the safe set is
  still shown as text, never run, and there is no JavaScript.

### Toward Typora

In order, each finished (tests, random edits, proof where SPARK) before the next:

1. The Table button and the Table menu (insert, rows and columns, align),
   in the mode's form.
2. GFM reading in full: `~~strike~~`, task list items, extended autolinks
   (pipe tables are read already).
3. Find and replace; word and character count.
4. Footnotes (`[^1]`, as GitHub reads them) and a heading outline pane.
5. Export to HTML (the renderer exists) and then PDF.
6. Later, each needing its own renderer (no JavaScript): math (`$…$`,
   `$$…$$`), GitHub alerts (`> [!NOTE]`), diagrams.
7. Last, by the owner's word ("We'll worry about spellchecker last"):
   spell check, from Encephalon's lexicon.

The aim, in the owner's words: "get Scriptor and Libellus to beat Typora."

Diagrams, the owner's idea (2026-12-30): "We can make a diagram creation app
that can be exported as TIFF and PNG." A separate app; a diagram is drawn
there, exported as a picture and placed in the document, so Scriptor needs
no diagram code and no JavaScript.
The owner, on exporting: "any work done in the diagram app should first be
screenshot as a TIFF by the app itself, and then also export as a PNG."

## Pipe tables are the default (2026-12-30)

The owner's decision: "Add pipe tables, since it's almost universal. And
make them the default without disregarding existing HTML tables." This
replaces the choice below of writing tables as HTML; strikethrough, task
lists and the rest stay HTML.

- Libellus reads GFM pipe tables (as cmark-gfm does), on by default.
- Scriptor's **Table** button, when it comes, writes a pipe table; Tab,
  Enter and the Table menu work as planned below, on the pipe table's
  cells. Cells hold Markdown, so emphasis and links in them are Markdown,
  not HTML; a pipe in a cell is written `\|`.
- The writer pads columns with spaces so the source lines up, as people
  write pipe tables by hand, and keeps the delimiter row's colons when a
  column is aligned.
- An HTML table already in a document is still drawn as a grid and its
  cells edited in place; Scriptor never rewrites it as a pipe table
  unasked. A table a pipe table cannot hold (a cell of several
  paragraphs, or a list) stays HTML.
- A `.mdeb` book's metadata is a pipe table now (`docs/mdeb.md`, section
  5); an HTML one is still read.

Today typing in a pipe table's cell already works: the page maps each cell
back to its bytes in the source, so a key lands in the cell it was typed in.

## Tables (2026-12-28)

Documents stay pure CommonMark. What GitHub Flavored Markdown adds is
written as HTML, which every CommonMark viewer passes through, as
Scriptor already writes highlight and underline:

<table>
<thead>
<tr><th>Feature</th><th>Written as</th></tr>
</thead>
<tbody>
<tr><td>Tables</td><td><code>&lt;table&gt;</code>, <code>&lt;tr&gt;</code>, <code>&lt;th&gt;</code>, <code>&lt;td&gt;</code></td></tr>
<tr><td>Strikethrough</td><td><code>&lt;s&gt;</code> (see below)</td></tr>
<tr><td>Task lists</td><td><code>&lt;input type="checkbox" disabled&gt;</code> in a list item</td></tr>
<tr><td>Bare web addresses</td><td>an autolink, <code>&lt;https://…&gt;</code></td></tr>
</tbody>
</table>

Libellus does not need a GFM parser for this: it needs to recognise a
safe set of HTML tags (`table`, `thead`, `tbody`, `tr`, `th`, `td`,
`s`, `del`, `ins`, `mark`, `u`, `sub`, `sup`, `input` as a disabled checkbox) so that
Lector and Scriptor draw them, and to show any other tag as text.

Strikethrough is `<s>`: it marks text that is no longer accurate but is
left to be seen (an old price, a crossed-out item), which is what the
button means. `<del>` and `<ins>` claim an edit history, deleted and
inserted text, and are kept for tracked changes if Scriptor ever has
them. Lector and Scriptor draw all three, since other people's
documents use either (GFM's `~~text~~` becomes `<del>`).

Creating and editing a table must be straightforward:

- A **Table** button makes a small table (a header row and one row of two
  cells) at the cursor, with the cursor in the first cell.
- **Tab** moves to the next cell. Tab in the last cell of a row adds a
  cell to that row when the row is the widest; Tab in the last cell of
  the table adds a new row. **Shift+Tab** moves back.
- **Enter** in a cell goes to the same cell of the next row, and adds a
  row when there is none. (A line break inside a cell is Shift+Enter,
  written as `<br>`.)
- The table is as wide and as tall as its contents need: columns size to
  their widest cell, rows to their tallest. The writer never pads or
  aligns the HTML by hand-counted spaces; it writes one row a line (and
  the table, head and body tags on lines of their own) so the source
  stays readable and diffs cleanly.
- Rows are kept rectangular: adding a cell to one row adds an empty cell
  to every other row at the same place.
- The metadata of a `.mdeb` book is such a table (`docs/mdeb.md`,
  section 5), so this is also how a book's metadata is edited.
- Removing rows and columns, and turning the first row into headers or
  back, go under a **Table** menu, like the list and heading menus.

Inside table cells, emphasis and links are written as HTML too (`<em>`,
`<strong>`, `<a href>`): CommonMark does not read Markdown inside an
HTML block unless blank lines separate it from the tags, so `*text*` in
a `<td>` would show its asterisks.

Example of what Scriptor writes:

```html
<table>
<thead>
<tr><th>Field</th><th>Value</th></tr>
</thead>
<tbody>
<tr><td>Title</td><td>The Road Home</td></tr>
<tr><td>Author</td><td><em>A. N. Author</em></td></tr>
</tbody>
</table>
```
