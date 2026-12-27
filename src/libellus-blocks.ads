--  The block structure of a CommonMark document (the spec's part 4 and 5):
--  paragraphs, headings, thematic breaks, code blocks, HTML blocks, block
--  quotes, lists and list items, as a tree in two arrays (nodes and content
--  lines), with no pointers. Inline content stays as lines of the source,
--  for Libellus.Inlines to read.
--
--  The parse follows the spec's appendix ("A parsing strategy"): each line
--  first continues the open containers, then may open new blocks, then is
--  added to the innermost open block, or continues a paragraph lazily.
package Libellus.Blocks with SPARK_Mode is

   type Node_Id is new Natural;
   No_Node : constant Node_Id := 0;

   type Line_Id is new Natural;

   type Block_Kind is
     (Root, Block_Quote, List, Item, Paragraph, Heading, Thematic_Break, Code_Block, HTML_Block);

   --  A content line: Spaces columns of space (from a tab only partly used
   --  by a container), then Source (First .. Last), empty when Last < First.
   type Line is record
      Spaces : Natural := 0;
      First  : Positive := 1;
      Last   : Natural := 0;
   end record;

   type Node is record
      Kind        : Block_Kind := Root;
      Parent      : Node_Id := No_Node;
      First_Child : Node_Id := No_Node;
      Last_Child  : Node_Id := No_Node;
      Next        : Node_Id := No_Node;
      Open        : Boolean := True;
      --  The source lines (from 1) it starts and ends on.
      Start_Line  : Natural := 0;
      End_Line    : Natural := 0;
      --  Whether the last line it took was blank: a list is loose when a
      --  blank line separates its items or their children (as cmark keeps it).
      Last_Line_Blank : Boolean := False;
      --  The node's content lines (a leaf's), Lines (First_Line .. Last_Line).
      First_Line  : Line_Id := 1;
      Last_Line   : Line_Id := 0;
      --  Heading: its level, 1 .. 6; Setext: whether it is one.
      Level       : Natural := 0;
      Setext      : Boolean := False;
      --  Code block: fenced or indented, the fence and the info string.
      Fenced       : Boolean := False;
      Fence_Char   : Character := ' ';
      Fence_Length : Natural := 0;
      Fence_Offset : Natural := 0;
      Info_First   : Positive := 1;
      Info_Last    : Natural := 0;
      --  HTML block: its kind, 1 .. 7 (the spec's start conditions).
      HTML_Kind    : Natural := 0;
      --  List and item: the marker, and the item's indentation.
      Ordered       : Boolean := False;
      Bullet        : Character := ' ';   --  '-', '+' or '*'; for an ordered list '.' or ')'
      Start         : Natural := 0;       --  an ordered list's first number
      Tight         : Boolean := True;
      Marker_Offset : Natural := 0;
      Padding       : Natural := 0;
   end record;

   type Node_Array is array (Node_Id range <>) of Node;
   type Line_Array is array (Line_Id range <>) of Line;

   type Status is (Parsed, Out_Of_Nodes, Out_Of_Lines, Too_Long);

   Max_Source : constant := 2 ** 30;

   --  A document has room for Max_Nodes blocks (the document itself is one)
   --  and Max_Lines content lines. 2 * Source'Length + 2 nodes and
   --  Source'Length + 1 lines are always enough.
   type Document (Max_Nodes : Node_Id; Max_Lines : Line_Id) is record
      Nodes  : Node_Array (1 .. Max_Nodes);
      Count  : Node_Id := 0;
      Lines  : Line_Array (1 .. Max_Lines);
      Used   : Line_Id := 0;
      Result : Status := Parsed;
   end record;

   function Valid (D : Document) return Boolean
   is (D.Count <= D.Max_Nodes and then D.Used <= D.Max_Lines);

   --  Read Source into D. The root is node 1 (of kind Root). When D is too
   --  small or Source too long, D.Result says so, and D holds the blocks of
   --  the lines read until then, every one closed.
   procedure Parse (Source : String; D : in out Document)
   with Pre  => D.Max_Nodes >= 1 and then D.Max_Lines < Line_Id'Last and then D.Max_Nodes < Node_Id'Last,
        Post => Valid (D) and then D.Count >= 1;

end Libellus.Blocks;
