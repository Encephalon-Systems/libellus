--  A document laid out for the screen: what Libellus.Blocks read, as text
--  lines, rules and boxes at their places on a long page, then drawn into
--  a Tabula canvas at a scroll position. Needs no display, so screens can
--  be drawn and saved for a test.
--
--  Nothing in the document runs. Raw HTML is shown as text; inline content
--  is shown as written until Libellus reads inlines (stage 3).
with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;  use Ada.Strings.Unbounded;
with Fenestra.Geometry;      use Fenestra.Geometry;
with Libellus.Blocks;
with Tabula;                 use Tabula;
with Tabula.Canvases;        use Tabula.Canvases;
with Tabula.Fonts;           use Tabula.Fonts;
with Tabula.Widgets;         use Tabula.Widgets;

package Lector.Pages is

   type Face is (Plain, Strong, Title_1, Title_2, Title_3, Code);

   type Page is limited private;

   --  Fonts for body text of Pixels.
   procedure Prepare (P : in out Page; Pixels : Positive);
   function Look (P : in out Page) return access Style;

   --  Lay Source, read into D, out for a column Width pixels wide.
   procedure Lay_Out (P : in out Page; Source : String; D : Libellus.Blocks.Document; Width : Positive);

   function Laid_Width (P : Page) return Natural;   --  0 until laid out
   function Height (P : Page) return Natural;       --  of the whole page

   --  The part of the page from Scroll pixels down, into Area.
   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural)
   with Pre => Valid (Area);

private

   type Mark_Kind is (Text, Fill_Rect, Box);

   --  One thing drawn on the page.
   type Mark is record
      Kind  : Mark_Kind := Text;
      Font  : Face := Plain;
      X, Y  : Integer := 0;      --  on the page, from its top left
      W, H  : Natural := 0;
      Words : Unbounded_String;
      Paint : Color := (0, 0, 0);
   end record;

   package Item_Vectors is new Ada.Containers.Vectors (Positive, Mark);

   type Style_Access is access Style;

   type Page is limited record
      Looks      : Style_Access := new Style;
      Title_1    : Font;
      Title_2    : Font;
      Title_3    : Font;
      Code       : Font;
      Items      : Item_Vectors.Vector;
      Laid_Width : Natural := 0;
      Height     : Natural := 0;
   end record;

end Lector.Pages;
