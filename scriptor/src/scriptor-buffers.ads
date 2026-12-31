--  The text being edited, in UTF-8, with a cursor, a selection and undo.
--  Positions count bytes: a position P lies between byte P and byte P + 1,
--  0 before the first. Every move and deletion goes a whole character at
--  a time, so a position is never inside one. No display here: what is
--  typed and what it does can be tested alone.
private with Scriptor.Texts;
private with Scriptor.Undo_Logs;

package Scriptor.Buffers with SPARK_Mode is

   type Buffer is limited private;

   --  The text, a fresh history, and the cursor at the start; not modified.
   procedure Load (B : in out Buffer; Text : String);
   function Text (B : Buffer) return String;
   function Length (B : Buffer) return Natural;

   function Cursor (B : Buffer) return Natural;
   function Anchor (B : Buffer) return Natural;   --  the selection's other end
   function Has_Selection (B : Buffer) return Boolean;
   function Selection_First (B : Buffer) return Natural;   --  the smaller end
   function Selection_Last (B : Buffer) return Natural;
   function Selected (B : Buffer) return String;

   --  Changed since Load or Mark_Saved (undoing back to there is not).
   function Modified (B : Buffer) return Boolean;
   procedure Mark_Saved (B : in out Buffer);

   --  Increases with every change to the text, undoing included: to know
   --  when to read the document again.
   function Version (B : Buffer) return Natural;

   -------------------------------------------------------------- editing

   --  Each replaces the selection when there is one.
   procedure Insert (B : in out Buffer; S : String);   --  typed or pasted
   procedure Backspace (B : in out Buffer);
   procedure Delete (B : in out Buffer);
   procedure Cut (B : in out Buffer);                  --  removes the selection

   procedure Undo (B : in out Buffer);
   procedure Redo (B : in out Buffer);
   function Can_Undo (B : Buffer) return Boolean;
   function Can_Redo (B : Buffer) return Boolean;

   ----------------------------------------------------------- formatting

   --  What the toolbar's buttons do, each one step to undo. A line format
   --  applies to every line the selection touches (or the cursor's); an
   --  inline one to the selection, or else to the word at the cursor.

   type Heading_Level is range 0 .. 6;   --  0: a paragraph
   procedure Set_Heading (B : in out Buffer; Level : Heading_Level);

   type List_Kind is (Bullets, Numbers);
   --  The lines become the list's items, or stop being when they all were.
   procedure Toggle_List (B : in out Buffer; Kind : List_Kind);
   function In_List (B : Buffer; Kind : List_Kind) return Boolean;   --  is the cursor's line an item?
   --  The lines become items of Kind (an item of the other kind changes
   --  kind, at the depth it is), or stop being items: Remove_List leaves
   --  their text as a paragraph, the items under them a list of their own.
   procedure Make_List (B : in out Buffer; Kind : List_Kind);
   procedure Remove_List (B : in out Buffer);
   --  The cursor's item one level deeper, under the item before it (Tab),
   --  or one level up (Shift+Tab), with the items under it.
   procedure Indent_Item (B : in out Buffer);
   procedure Outdent_Item (B : in out Buffer);
   function Can_Indent (B : Buffer) return Boolean;
   function Can_Outdent (B : Buffer) return Boolean;
   procedure Toggle_Quote (B : in out Buffer);
   procedure Toggle_Code_Block (B : in out Buffer);

   type Inline_Kind is (Strong, Emphasis, Code);   --  **x**, *x*, `x`
   procedure Toggle_Inline (B : in out Buffer; Kind : Inline_Kind);
   function Inline_Mark (B : Buffer; Kind : Inline_Kind) return Boolean;   --  is it already?

   --  What CommonMark has no marks for is written as inline HTML, which a
   --  CommonMark reader keeps: <mark>x</mark>, <u>x</u>, <s>x</s>. Toggled
   --  as the inline marks are: on the selection or the word at the cursor,
   --  or off from the tags around them on their line.
   type Tag_Kind is (Highlight, Underline, Strike);
   procedure Toggle_Tag (B : in out Buffer; Kind : Tag_Kind);
   function Tag_Mark (B : Buffer; Kind : Tag_Kind) return Boolean;   --  is it already?
   function Heading_Of (B : Buffer) return Heading_Level;   --  the cursor's line

   --  A link to Address, [text](Address): the selection is its text, or
   --  else the address is. A picture, ![description](Address): the
   --  selection describes it, or else the file's name does. The cursor
   --  after it. An address with a space or a bracket is written <so>.
   procedure Insert_Link (B : in out Buffer; Address : String);
   procedure Insert_Picture (B : in out Buffer; Address : String);
   procedure Insert_Rule (B : in out Buffer);   --  a line across, on a line of its own

   ------------------------------------------------------- on the page

   --  Typing on the drawn page, as in a word processor.

   --  A new paragraph, list item or quoted paragraph; on an empty item,
   --  the list's end; in a code block, a new line of code.
   procedure Page_Enter (B : in out Buffer);

   --  At a block's start: right after a heading's, an item's or a quote's
   --  marks, or at the start of a line.
   function At_Block_Start (B : Buffer) return Boolean;
   --  At a block's start, Backspace takes away its marks, or else joins it
   --  to the block before.
   procedure Join_Back (B : in out Buffer) with Pre => At_Block_Start (B);
   --  At a line's end, Delete brings the next block's text up to it.
   function At_Line_End (B : Buffer) return Boolean;
   --  Down past the last line, when the text ends in a code block: a new
   --  paragraph after it, as typing at the end would go on in the code.
   procedure Leave_Last_Block (B : in out Buffer);
   procedure Join_Forward (B : in out Buffer);

   --  Take away bytes First + 1 .. Last: one character the page shows.
   procedure Remove (B : in out Buffer; First, Last : Natural);

   ------------------------------------------------------------- finding

   --  Finding Pattern in the text: the letters A to Z match either case,
   --  every other byte only itself, and a match never starts or ends
   --  inside a character. An empty Pattern is never found.

   --  The match nearest From and selects it: forward, the first starting
   --  at or after From, else the first in the text; backward, the last
   --  starting before From, else the last in the text.
   procedure Find (B : in out Buffer; Pattern : String; From : Natural; Backward : Boolean; Found : out Boolean);
   --  The next match after the selection (or before it, Backward).
   procedure Find_Next (B : in out Buffer; Pattern : String; Backward : Boolean; Found : out Boolean);
   --  Matches in the text, each counted after the one before it ends.
   function Count_Matches (B : Buffer; Pattern : String) return Natural;
   --  Which of them the selection is, from 1; 0 when it is none.
   function Match_Number (B : Buffer; Pattern : String) return Natural;
   --  The selection, when it is a match, becomes By (one step to undo);
   --  then the next match is selected.
   procedure Replace_Found (B : in out Buffer; Pattern, By : String; Found : out Boolean);
   --  Every match becomes By, as one step to undo; Count of them.
   procedure Replace_All (B : in out Buffer; Pattern, By : String; Count : out Natural);

   ------------------------------------------------------------- moving

   --  Extend: keep the anchor where it is, so the selection grows.
   procedure Left (B : in out Buffer; Extend : Boolean := False);
   procedure Right (B : in out Buffer; Extend : Boolean := False);
   procedure Up (B : in out Buffer; Lines : Positive := 1; Extend : Boolean := False);
   procedure Down (B : in out Buffer; Lines : Positive := 1; Extend : Boolean := False);
   procedure Line_Start (B : in out Buffer; Extend : Boolean := False);
   procedure Line_End (B : in out Buffer; Extend : Boolean := False);
   procedure Text_Start (B : in out Buffer; Extend : Boolean := False);
   procedure Text_End (B : in out Buffer; Extend : Boolean := False);
   procedure Select_All (B : in out Buffer);
   --  To a position (a click): moved back to a character's start.
   procedure Place (B : in out Buffer; Position : Natural; Extend : Boolean := False);

   -------------------------------------------------------------- lines

   function Line_Count (B : Buffer) return Positive;    --  an empty text has one
   function Line_Of (B : Buffer; Position : Natural) return Positive;
   --  The bytes of line N (from 1), without its line ending.
   function Line_First (B : Buffer; N : Positive) return Natural;   --  a position
   function Line_Last (B : Buffer; N : Positive) return Natural;    --  likewise, its end
   --  Characters (not bytes) from the start of its line to Position.
   function Column_Of (B : Buffer; Position : Natural) return Natural;

private

   type Kind_Of_Change is (None, Typing, Other);

   type Buffer is limited record
      Data           : Scriptor.Texts.Text;
      Cursor, Anchor : Natural := 0;
      Goal           : Natural := 0;        --  the column Up and Down keep to
      Has_Goal       : Boolean := False;
      History        : Scriptor.Undo_Logs.Log;   --  undo and redo
      Last_Change    : Kind_Of_Change := None;
      Edits          : Natural := 0;        --  the text this is: an edit count
      Next_Edit      : Natural := 0;        --  never reused, so a count is one text
      Saved_At       : Natural := 0;
      Changes        : Natural := 0;        --  for Version
      Joined_Next    : Boolean := False;    --  the next step joins the one kept before it
   end record;

end Scriptor.Buffers;
