--  A document laid out for the screen: what Libellus.Blocks read, as text
--  lines, rules and boxes at their places on a long page, then drawn into
--  a Tabula canvas at a scroll position. Needs no display, so screens can
--  be drawn and saved for a test.
--
--  Nothing in the document runs, and nothing is fetched. Raw HTML is shown
--  as text; a picture alone in its paragraph is drawn, from a file beside
--  the document (Lector.Pictures), with its description under it, and any
--  other picture is shown as its description; a link is only shown, and
--  Link_At says where it leads. The exception is the few tags a CommonMark
--  document uses for what Markdown has no syntax for (Libellus.Markup):
--  a table is drawn as a table, <sub> and <sup> as small letters, a
--  checkbox as a box, and so on.
with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;  use Ada.Strings.Unbounded;
with Fenestra.Geometry;      use Fenestra.Geometry;
with Libellus.Blocks;
with Libellus.Inlines;
with Tabula;                 use Tabula;
with Tabula.Canvases;        use Tabula.Canvases;
with Tabula.Fonts;           use Tabula.Fonts;
with Tabula.Widgets;         use Tabula.Widgets;

package Lector.Pages is

   type Page is limited private;

   --  Fonts for body text of Pixels.
   procedure Prepare (P : in out Page; Pixels : Positive);
   function Look (P : in out Page) return access Style;

   --  Lay Source, its blocks read into D and its inlines into Text, out for
   --  a column Width pixels wide.
   procedure Lay_Out (P : in out Page; Source : String; D : Libellus.Blocks.Document;
                      Text : Libellus.Inlines.Content; Width : Positive);

   function Laid_Width (P : Page) return Natural;   --  0 until laid out

   --  The folder the document is in, with its final '/': a picture's
   --  address is read from there. Takes effect at the next Lay_Out.
   procedure Set_Folder (P : in out Page; Folder : String);

   --  The colours the page is drawn in: Institutional unless set.
   procedure Set_Theme (P : in out Page; T : Theme);

   --  Lay the page out on sheets, as for printing: the first sheet's text
   --  begins Top pixels down, each sheet holds Text_Height pixels of it,
   --  and the next sheet's text begins Step pixels below. A line is never
   --  cut between two sheets; it goes to the next one. A Step of 0 (the
   --  default) is one long page. Takes effect at the next Lay_Out.
   procedure Set_Sheets (P : in out Page; Top, Text_Height, Step : Natural)
   with Pre => Step = 0 or else Step > Text_Height;
   --  How many sheets the page takes: 1 when it is not laid on sheets.
   function Sheets (P : Page) return Positive;
   --  Lay out again at the next Lay_Out, as for another document.
   procedure Forget_Layout (P : in out Page);
   function Height (P : Page) return Natural;       --  of the whole page

   --  The part of the page from Scroll pixels down, into Area.
   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural)
   with Pre => Valid (Area);

   --  Where the link or picture at X, Y on the page leads, as the document
   --  says it; "" when there is none there.
   function Link_At (P : Page; X, Y : Integer) return String;

   --  The checkbox drawn at X, Y on the page, an <input type="checkbox">
   --  or a task item's box (Is_Task, GFM's [ ] or [x]): where its tag or
   --  marker is in the source, bytes First .. Last, and whether it is
   --  checked. Found is False when there is none there. An editor ticks one
   --  by writing its tag or marker again.
   procedure Checkbox_At
     (P : in out Page; X, Y : Integer; First, Last : out Natural; Checked, Is_Task, Found : out Boolean);

   ------------------------------------------------------ the page and its text

   --  Every character on the page that was written in the source knows
   --  where: an editor puts its cursor on the page, and reads a click on
   --  the page as a place in the text. Positions are an editor's: P lies
   --  between bytes P and P + 1 of the source, 0 before the first.

   --  Where the cursor at Position belongs on the page (from its top);
   --  False when the page shows nothing near it.
   procedure Caret (P : in out Page; Position : Natural; X, Y : out Integer; H : out Natural; Found : out Boolean);

   --  The source bytes First .. Last of the character the page shows
   --  nearest before Position (or after it): for Backspace and Delete, which
   --  take what is seen and leave the marks around it.
   procedure Char_Before (P : Page; Position : Natural; First, Last : out Natural; Found : out Boolean);
   procedure Char_After (P : Page; Position : Natural; First, Last : out Natural; Found : out Boolean);

   --  The position nearest X, Y on the page; False where nothing is.
   procedure Position_At (P : in out Page; X, Y : Integer; Position : out Natural; Found : out Boolean);

   --  As Draw, with the source's bytes First + 1 .. Last shown selected
   --  and the cursor (when Cursor_Shown) at Position.
   procedure Draw_Editing
     (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural;
      Sel_First, Sel_Last : Natural; Position : Natural; Cursor_Shown : Boolean)
   with Pre => Valid (Area);

private

   type Size is (Body_Size, Title_1, Title_2, Title_3, Small);   --  Small: <sub>, <sup>
   type Cut is (Regular, Italic, Bold, Bold_Italic, Mono, Mono_Bold);
   type Face is record
      Big : Size := Body_Size;
      Is_A : Cut := Regular;
   end record;
   type Font_Table is array (Size, Cut) of Font;

   --  Keep: not drawn; what it covers goes onto one sheet whole (a table's row).
   --  Picture: Words is its address, W by H the size Lector.Pictures gave.
   type Mark_Kind is (Text, Fill_Rect, Box, Keep, Picture);

   --  One thing drawn on the page.
   type Mark is record
      Kind  : Mark_Kind := Text;
      Font  : Face;
      X, Y  : Integer := 0;      --  on the page, from its top left
      W, H  : Natural := 0;
      Words : Unbounded_String;
      Paint : Color := (0, 0, 0);
      Span  : Boolean := False;  --  a code span: on a ground of its own
      Link  : Natural := 0;      --  in Links, 0 for none
      --  Inside <mark>, <u>, <s> (or <del>, <ins>): the HTML a document
      --  uses for what CommonMark has no marks for, drawn as what it means.
      Highlight, Underline, Strike : Boolean := False;
      Rise  : Integer := 0;      --  above the line (<sup>) or, below 0, under it (<sub>)
      From  : Positive := 1;     --  a text's first in Sources: one for each byte of Words
   end record;

   package Item_Vectors is new Ada.Containers.Vectors (Positive, Mark);
   package Link_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);
   --  Where a byte on the page was in the source, from 1; 0 for one that
   --  was not written there (a bullet, a word Lector adds).
   package Source_Vectors is new Ada.Containers.Vectors (Positive, Natural);

   type Style_Access is access Style;

   type Checkbox_Place is record
      First, Last : Positive := 1;   --  its tag or task marker, in the source
      Checked     : Boolean := False;
      Is_Task     : Boolean := False;   --  a task item's [ ] or [x]
   end record;
   package Checkbox_Vectors is new Ada.Containers.Vectors (Positive, Checkbox_Place);

   type Page is limited record
      Looks      : Style_Access := new Style;
      Fonts      : Font_Table;
      Items      : Item_Vectors.Vector;
      Links      : Link_Vectors.Vector;
      Checkboxes : Checkbox_Vectors.Vector;
      Sources    : Source_Vectors.Vector;
      Source     : Unbounded_String;   --  what was laid out
      Folder     : Unbounded_String;   --  Set_Folder's
      Laid_Width : Natural := 0;
      Height     : Natural := 0;
      Colours    : Theme := Institutional;
      Sheet_Top, Sheet_Text, Sheet_Step : Natural := 0;   --  Set_Sheets'
   end record;

end Lector.Pages;
