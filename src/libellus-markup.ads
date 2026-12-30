--  The few HTML tags a CommonMark document uses for what Markdown has no
--  syntax for (tables, strikethrough, task lists, highlight, audio and
--  video...), as docs/mdeb.md lists them: recognised exactly, so that a
--  reader can draw what they mean. Every other tag, and these with any
--  other attribute, is not recognised, and stays text. Nothing here runs,
--  fetches or plays.
package Libellus.Markup with SPARK_Mode, Pure is

   type Tag_Name is
     (None,
      --  A table's structure.
      Table, Head, Rows, Row, Header_Cell, Cell,
      --  Inline.
      Emphasis,       --  em, i
      Strong,         --  strong, b
      Code,           --  code
      Mark,           --  mark
      Underline,      --  u
      Inserted,       --  ins
      Struck,         --  s
      Deleted,        --  del
      Subscript,      --  sub
      Superscript,    --  sup
      Break,          --  br, with no closing tag
      Anchor,         --  a, with an href and nothing else
      Checkbox,       --  input type="checkbox", with no closing tag
      --  Media: audio and video (src, controls, loop, muted, autoplay,
      --  preload, title; a video's poster, width, height too), and inside
      --  them source (src, type; no closing tag). What is between a media
      --  tag and its closing tag is its description. A reader never
      --  fetches a media file from the web, and never starts one itself:
      --  autoplay is read, and never acted on.
      Audio, Video, Media_Source);

   subtype Structure is Tag_Name range Table .. Cell;

   type Tag is record
      Name    : Tag_Name := None;
      Closing : Boolean := False;
      Last    : Natural := 0;         --  where its '>' is
      --  An anchor's href, or a media tag's src, as written (entities not
      --  read): S (Href_First .. Href_Last), empty when there is none.
      Href_First : Positive := 1;
      Href_Last  : Natural := 0;
      Checked : Boolean := False;     --  a checkbox's
   end record;

   --  The tag that starts at S (I), a '<', and ends by S (Last); Name =
   --  None when it is not one of these.
   procedure Read_Tag (S : String; I : Positive; Last : Natural; T : out Tag)
   with Pre  => I in S'Range and then Last <= S'Last and then S'Last < Positive'Last,
        Post => (if T.Name /= None
                 then T.Last in I + 1 .. Last
                      and then (if T.Href_Last >= T.Href_First
                                then T.Href_First > I and then T.Href_Last < T.Last))
                and then (if T.Name = None then T.Last = 0);

   --  One cell of a table: its row and column (from 1), whether it is a
   --  header, and what it holds, S (First .. Last), which may be empty.
   type Table_Cell is record
      Row, Column : Positive := 1;
      Header      : Boolean := False;
      First       : Positive := 1;
      Last        : Natural := 0;
   end record;

   type Cell_Array is array (Positive range <>) of Table_Cell;

   --  Whether S (First .. Last), an HTML block, is a table and nothing
   --  else: <table>, rows (<tr>) of cells (<th>, <td>) each closed, maybe
   --  inside <thead> and <tbody>, with only spaces and line ends between
   --  them. A cell holds text and the inline tags above; a structure tag
   --  in it means this is not a table. The first Count of Cells are its
   --  cells in order; Ok is False when it is not a table or has more cells
   --  than Cells holds.
   procedure Read_Table
     (S : String; First : Positive; Last : Natural; Cells : out Cell_Array; Count : out Natural; Ok : out Boolean)
   with Pre  => First in S'Range and then Last <= S'Last and then S'Last < Positive'Last
                and then Cells'First = 1,
        Post => Count <= Cells'Length
                and then (if Ok then Count >= 1
                          and then (for all K in 1 .. Count =>
                                      Cells (K).First >= First
                                      and then Cells (K).Last <= Last
                                      and then Cells (K).Last >= Cells (K).First - 1));

end Libellus.Markup;
