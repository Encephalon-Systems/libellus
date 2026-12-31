# CommonMark test document

This file uses every construct in CommonMark 0.31.2 once at least, with the
spec's harder cases beside the plain ones. Open it in Lector or Scriptor to
look at it. Each section says what to look for.

`commonmark_test.html` is what CommonMark makes of it, raw HTML passed
through as in the spec's own examples. `commonmark_test.safe.html` is what
Libellus's safe renderer makes of it: raw HTML as text. `test_libellus`
checks both.

## 1. Headings

# Level one
## Level two
### Level three
#### Level four
##### Level five
###### Level six

####### Seven hashes is a paragraph, not a heading.

#Without a space is a paragraph too.

## Closing hashes are dropped ##

### A heading ending in a hash: C# ###

Setext level one
================

Setext level two
----------------

  ## Indented by two: still a heading

    # Indented by four: a code block, not a heading

## 2. Paragraphs and line breaks

A paragraph's lines
are joined by a soft break,
which is shown as a space.

A backslash at the end of a line\
makes a hard break.

Two spaces at the end of a line  
make a hard break too.

A backslash at the end of a paragraph is kept as text\

   Up to three spaces of indent are dropped from a paragraph.

## 3. Emphasis

*Emphasis* and _emphasis_, **strong** and __strong__, ***both*** and
___both___.

*Emphasis with **strong** inside* and **strong with *emphasis* inside**.

An intra*word*emphasis with stars, but snake_case_words stay as they are.

A star with spaces round it * is not emphasis *, and a line that starts
with a star and a space is a list item, as section 8 shows.

**Unclosed strong stays as text.

*Nested *emphasis* is fine*, and so is **a [link](https://example.org) in strong**.

Rule of three: ***strong** then emphasis* and *emphasis then **strong***.

## 4. Code spans

Use `printf()` here, ``a span with a ` backtick``, and `` `ticks` `` with
spaces trimmed once.

`code spans *ignore* [markup](here) and \escapes`

A span can run
`across a
line break`, which becomes a space.

An unmatched `` backtick run stays as text.

## 5. Links

An [inline link](https://commonmark.org), one [with a title](https://commonmark.org "CommonMark"),
one [with parentheses](https://en.wikipedia.org/wiki/Markdown_(disambiguation)),
and one [with an angle-bracket destination](<https://example.org/a path>).

A [full reference][spec], a [collapsed reference][], and a [shortcut reference].

Labels match without case: [THE SPEC][Spec].

[spec]: https://spec.commonmark.org/0.31.2/ "The spec"
[collapsed reference]: https://example.org/collapsed
[shortcut reference]: https://example.org/shortcut 'Single quotes'

[An undefined reference] is plain text in brackets.

Autolinks: <https://commonmark.org> and <mailto:someone@example.org> and
<someone@example.org>. A bare https://example.org is not a link.

[Links do not nest [inner](https://example.org/inner)](https://example.org/outer)

## 6. Images

![A small picture](picture.png)

![A picture with a title](picture.png "Its title")

![The *alt* text is plain](picture.png) and a [![linked picture](picture.png)](https://example.org).

![reference picture][pic]

[pic]: picture.png

## 7. Block quotes

> A quoted paragraph
continues lazily on a line without the marker.
>
> A second paragraph in the same quote.

> Quotes nest:
>
> > Two deep
> >
> > > Three deep

> # A heading in a quote
>
> - A list in a quote
> - with two items
>
> ```
> code in a quote
> ```

## 8. Lists

- A tight bullet list
- with three items
- and no blank lines

+ Plus signs start a new list
+ because the marker changed

* Stars work as well

1. An ordered list
2. counts up
3. from one

A list's first number is its start:

7. An ordered list may start at seven
8. and carry on.

1) Parentheses work as the delimiter
2) as well as periods

- A loose list

- has blank lines between its items,

- so each item is a paragraph.

- An item can hold several blocks.

  Its second paragraph is indented to the item's content.

      indented code inside an item

  > and a quote

- Nested lists:
  - second level
    - third level
      - fourth level
  - back to the second
1. A new list starts when the marker type changes.

- [ ] A task box: GFM, which Libellus reads, draws one; CommonMark keeps the brackets as text.

A paragraph
- can be interrupted by a bullet list.

A paragraph can be interrupted by a list that starts at one:
1. like this.

But this paragraph runs on, because a list starting at another number
2. cannot interrupt a paragraph.

## 9. Code blocks

    An indented code block
    keeps   its   spacing
    and *does not* read **markup**.

```
A fenced code block with no language.
```

```ada
procedure Hello is
begin
   Put_Line ("Hello");
end Hello;
```

~~~ python
# Tildes work as a fence, and the info string names the language.
print("hello")
~~~

````
A longer fence can hold a shorter one:
```
not the end
```
````

```
A fence left open runs to the end of its container.
```

## 10. Thematic breaks

***

---

___

 * * *

- - -

## 11. HTML

<div>
An HTML block is passed through as it is,
*without* reading Markdown inside.
</div>

<div>

*With a blank line after the tag, Markdown is read again.*

</div>

<!-- A comment is an HTML block. -->

Inline HTML: <mark>highlighted</mark>, <u>underlined</u>, <s>struck</s>,
<b>bold</b>, <i>italic</i>, and <span title="x">a span</span>.

<script>
alert("A safe renderer must never run this.");
</script>

A [javascript link](javascript:alert(1)) keeps its destination in
CommonMark; Libellus, by design, sends it nowhere.

## 12. Escapes and entities

\*not emphasis\* \_not emphasis\_ \`not code\` \# not a heading
\[not a link\](nowhere) \<not a tag\> \\ a backslash

A backslash before a letter is kept: \a \b.

Named: &copy; &amp; &lt; &gt; &quot; &hearts; &nbsp;(non-breaking space)
&ClockwiseContourIntegral;.

Decimal: &#35; &#1234; &#992;. Hexadecimal: &#x22; &#XD06; &#xcab;.

Not entities: &nosuchname; &#87654321; &copy without a semicolon.

`&copy;` in code is not decoded.

## 13. Unicode

Accents: café, naïve, Ångström. Greek: λόγος. Cyrillic: книга.
Emphasis around Unicode: *ὕδωρ* and **Grüße**.

Case-folded labels: [STRASSE][] matches its lowercase definition.

[straße]: https://example.org/strasse

## 14. Tabs

→	A tab after text is kept.

-	A list item after a tab.

Outside the list,

	A tab at the start of a line is an indented code block.

## 15. What GFM adds, written as HTML

GitHub Flavored Markdown adds tables, strikethrough, task lists and
bare web addresses. A document read by any CommonMark parser writes them
as HTML instead, which CommonMark passes through. (See `docs/mdeb.md`,
section 6.)

### Tables

A table is an HTML block, a row to a line. Look for a grid of two
columns with a header row.

<table>
<thead>
<tr><th>Field</th><th>Value</th></tr>
</thead>
<tbody>
<tr><td>Title</td><td>The Road Home</td></tr>
<tr><td>Author</td><td><em>A. N. Author</em></td></tr>
<tr><td>Licence</td><td><a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a></td></tr>
<tr><td>Empty</td><td></td></tr>
</tbody>
</table>

Inside an HTML block Markdown is not read, so emphasis and links in a
cell are HTML too. This cell shows its asterisks:

<table>
<tr><td>*not emphasis*</td><td><em>emphasis</em></td></tr>
</table>

A cell holding a line break:

<table>
<tr><th>Address</th></tr>
<tr><td>1 Long Road<br>Westtown</td></tr>
</table>

### Strikethrough, deletions and insertions

The price was <s>£20</s> £15: struck through, still to be seen.

The meeting is on <del>Monday</del> <ins>Tuesday</ins>: an edit, the
deletion struck through and the insertion underlined.

### Task lists

- <input type="checkbox" disabled> A task not yet done
- <input type="checkbox" checked disabled> A task done
- An item that is not a task

### Highlight, underline, subscripts and superscripts

<mark>Highlighted</mark>, <u>underlined</u>, H<sub>2</sub>O, and
E = mc<sup>2</sup>.

### Web addresses

GFM links a bare www.example.org; CommonMark does not, so it stays text.
Written as an autolink it is a link: <https://www.example.org>.

## End

If everything above reads as its section says, the reader handles
CommonMark.
