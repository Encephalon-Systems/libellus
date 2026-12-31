--  The inline content of paragraphs and headings (the spec's part 6):
--  backslash escapes, entity and numeric character references, code spans,
--  emphasis, links and images, autolinks, raw HTML, hard and soft line
--  breaks, and the link reference definitions (part 4.7) that links use;
--  and GitHub Flavored Markdown's strikethrough (~one~ or ~~two~~ tildes,
--  as cmark-gfm reads them) and task list items (Task_Of).
--
--  Each paragraph's or heading's lines are copied into one text, without
--  the spaces that begin its lines, joined by line feeds; inlines are
--  ranges of that text. Like the blocks, the inlines are a tree in an
--  array, with no pointers: one Container per block, under which are its
--  inlines.
--
--  The parse follows the spec's appendix: a delimiter stack for emphasis,
--  a bracket stack for links and images.
with Libellus.Blocks;

package Libellus.Inlines with SPARK_Mode is

   use type Blocks.Node_Id;

   type Inline_Id is new Natural;
   No_Inline : constant Inline_Id := 0;

   type Inline_Kind is
     (Container,    --  the root of one block's inlines
      Text,         --  Text (First .. Last), as it is
      Char,         --  One (and Two): a character reference or an escaped NUL
      Soft_Break,
      Hard_Break,
      Code,         --  Text (First .. Last); line feeds show as spaces
      Emphasis,
      Strong,
      Strikethrough,   --  GFM's ~~text~~
      Link,         --  to Text (Dest_First .. Dest_Last), titled Text (Title_First .. Title_Last)
      Image,        --  likewise; its children are its description
      Raw_HTML,     --  Text (First .. Last), never passed on by the safe renderer
      Table_Row,    --  a pipe table's row, under its Container; the first is the header
      --  One cell of a row, its inlines under it: Source (Dest_First ..
      --  Dest_Last) is the cell as written, Text (First .. Last) as read.
      Table_Cell);

   type Inline is record
      Kind        : Inline_Kind := Container;
      Parent      : Inline_Id := No_Inline;
      First_Child : Inline_Id := No_Inline;
      Last_Child  : Inline_Id := No_Inline;
      Next        : Inline_Id := No_Inline;
      Prev        : Inline_Id := No_Inline;
      First       : Positive := 1;
      Last        : Natural := 0;
      One, Two    : Code_Point := 0;
      --  Link and image: the destination and the title as written (their
      --  escapes and references still to be read), and how to read them.
      Dest_First  : Positive := 1;
      Dest_Last   : Natural := 0;
      Has_Title   : Boolean := False;
      Title_First : Positive := 1;
      Title_Last  : Natural := 0;
      Autolink    : Boolean := False;   --  the destination is literal: no escapes
      Mail        : Boolean := False;   --  an email autolink: "mailto:" before it
   end record;

   type Inline_Array is array (Inline_Id range <>) of Inline;
   type Root_Array is array (Blocks.Node_Id range <>) of Inline_Id;
   type Flag_Array is array (Blocks.Node_Id range <>) of Boolean;

   --  A link reference definition: its normalised label in Labels, its
   --  destination and title in Text.
   type Reference is record
      Label_First, Dest_First, Title_First : Positive := 1;
      Label_Last, Dest_Last, Title_Last    : Natural := 0;
      Has_Title                            : Boolean := False;
   end record;
   type Reference_Array is array (Positive range <>) of Reference;

   --  Working room for one block's parse: the delimiter and bracket stacks.
   type Delimiter is record
      Node           : Inline_Id := No_Inline;
      Ch             : Character := '*';
      Count, Initial : Natural := 0;
      Can_Open       : Boolean := False;
      Can_Close      : Boolean := False;
      Prev, Next     : Natural := 0;     --  in the stack, 0 for none
   end record;
   type Delimiter_Array is array (Positive range <>) of Delimiter;

   type Bracket is record
      Node          : Inline_Id := No_Inline;
      Image         : Boolean := False;
      Active        : Boolean := True;
      Bracket_After : Boolean := False;   --  another '[' came after it
      After         : Positive := 1;      --  where its text starts
      Bottom        : Natural := 0;       --  the top of the delimiter stack when it was pushed
   end record;
   type Bracket_Array is array (Positive range <>) of Bracket;

   type Status is (Read, Out_Of_Room);

   --  GFM's task list items: a list item whose first block is a paragraph
   --  beginning with [ ], [x] or [X] and then a space or tab (or a vertical
   --  tab or form feed, as cmark-gfm has it). The block parser takes the
   --  marker (Blocks.Node.Task_At), so it is not the paragraph's text; these
   --  are copied from there. Unlike cmark-gfm, which looks for "[x]" anywhere on
   --  the line and reads only items whose marker starts their line, the
   --  marker alone says whether it is ticked, and an item in a quote, in
   --  another item on the same line, or after a blank first line is one
   --  too, as the GFM spec says.
   type Task_Mark is (No_Task, Unticked, Ticked);
   type Task_Array is array (Blocks.Node_Id range <>) of Task_Mark;
   type Place_Array is array (Blocks.Node_Id range <>) of Natural;

   type Content (Max_Text    : Natural;
                 Max_Inlines : Inline_Id;
                 Max_Blocks  : Blocks.Node_Id;
                 Max_Refs    : Natural;
                 Max_Labels  : Natural;
                 Max_Stack   : Natural)
   is record
      Text      : String (1 .. Max_Text);
      Text_Used : Natural := 0;
      Nodes     : Inline_Array (1 .. Max_Inlines);
      Count     : Inline_Id := 0;
      Root_Of   : Root_Array (1 .. Max_Blocks) := [others => No_Inline];
      --  A paragraph that was nothing but link reference definitions (or a
      --  task item's marker alone).
      Hidden    : Flag_Array (1 .. Max_Blocks) := [others => False];
      --  An item's task marker, and where its "[" is in the source (0 for none).
      Task_Of   : Task_Array (1 .. Max_Blocks) := [others => No_Task];
      Task_At   : Place_Array (1 .. Max_Blocks) := [others => 0];
      Refs      : Reference_Array (1 .. Max_Refs);
      Ref_Count : Natural := 0;
      Labels    : String (1 .. Max_Labels);
      Labels_Used : Natural := 0;
      Delims    : Delimiter_Array (1 .. Max_Stack);
      Brackets  : Bracket_Array (1 .. Max_Stack);
      Result    : Status := Read;
   end record;

   --  Room that is always enough for a document read from Source.
   function Text_Room (Source : String) return Natural is (Source'Length + 16)
   with Pre => Source'Length <= Blocks.Max_Source;
   function Inline_Room (Source : String) return Inline_Id
   is (Inline_Id (2 * Natural'Min (Source'Length, Natural'Last / 2 - 16) + 16))
   with Pre => Source'Length <= Blocks.Max_Source;
   function Reference_Room (Source : String) return Natural is (Source'Length / 4 + 1)
   with Pre => Source'Length <= Blocks.Max_Source;
   --  Case folding can triple a label's length.
   function Label_Room (Source : String) return Natural
   is (3 * Natural'Min (Source'Length, (Natural'Last - 32) / 3) + 16)
   with Pre => Source'Length <= Blocks.Max_Source;
   function Stack_Room (Source : String) return Natural
   is (2 * Natural'Min (Source'Length, Natural'Last / 2 - 16) + 16)
   with Pre => Source'Length <= Blocks.Max_Source;

   --  S with its backslash escapes and character references read, as a
   --  link's destination or title is: into Into (Into'First .. Last).
   --  Into'Length >= 2 * S'Length is always enough; what does not fit is
   --  left out.
   procedure Unescape (S : String; Into : in out String; Last : out Natural)
   with Pre  => S'Last < Positive'Last - 2 and then Into'First = 1 and then Into'Last >= 0,
        Post => Last <= Into'Last;

   --  Read the inlines of D's paragraphs, headings and pipe tables into C:
   --  Root_Of gives a block's inlines (a table's: its rows, the delimiter
   --  row left out, each with its first Columns cells; a row with fewer has
   --  only those); Hidden marks a paragraph that was nothing but link
   --  reference definitions, which is not shown.
   procedure Read (Source : String; D : Blocks.Document; C : in out Content)
   with Pre => Source'Last < Positive'Last and then Blocks.Valid (D)
               and then C.Max_Blocks >= D.Max_Nodes and then C.Max_Inlines >= 1
               and then C.Max_Inlines < Inline_Id'Last and then C.Max_Text <= Blocks.Max_Source + 16
               and then C.Max_Labels < Natural'Last;

end Libellus.Inlines;
