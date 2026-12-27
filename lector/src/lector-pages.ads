--  A document laid out for the screen: what Libellus.Blocks read, as text
--  lines, rules and boxes at their places on a long page, then drawn into
--  a Tabula canvas at a scroll position. Needs no display, so screens can
--  be drawn and saved for a test.
--
--  Nothing in the document runs, and nothing is fetched. Raw HTML is shown
--  as text, a picture as its description; a link is only shown, and
--  Link_At says where it leads.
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
   --  Lay out again at the next Lay_Out, as for another document.
   procedure Forget_Layout (P : in out Page);
   function Height (P : Page) return Natural;       --  of the whole page

   --  The part of the page from Scroll pixels down, into Area.
   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural)
   with Pre => Valid (Area);

   --  Where the link or picture at X, Y on the page leads, as the document
   --  says it; "" when there is none there.
   function Link_At (P : Page; X, Y : Integer) return String;

private

   type Size is (Body_Size, Title_1, Title_2, Title_3);
   type Cut is (Regular, Italic, Bold, Bold_Italic, Mono, Mono_Bold);
   type Face is record
      Big : Size := Body_Size;
      Is_A : Cut := Regular;
   end record;
   type Font_Table is array (Size, Cut) of Font;

   type Mark_Kind is (Text, Fill_Rect, Box);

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
   end record;

   package Item_Vectors is new Ada.Containers.Vectors (Positive, Mark);
   package Link_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);

   type Style_Access is access Style;

   type Page is limited record
      Looks      : Style_Access := new Style;
      Fonts      : Font_Table;
      Items      : Item_Vectors.Vector;
      Links      : Link_Vectors.Vector;
      Laid_Width : Natural := 0;
      Height     : Natural := 0;
   end record;

end Lector.Pages;
