--  A question in a box over the screen, with two buttons: Yes's on the
--  right, No's on its left. No has the focus first, so Enter alone never
--  says yes; Tab moves between them, Escape is No. While it is open the
--  program reads nothing else.
with Fenestra.Geometry;  use Fenestra.Geometry;
with Tabula.Canvases;    use Tabula.Canvases;
with Tabula.Widgets;     use Tabula.Widgets;
with Tabula.Windows;     use Tabula.Windows;

package Lector.Asking is

   type Answer is (None, Yes, No);

   type Box is record
      Open      : Boolean := False;
      On_Yes    : Boolean := False;   --  the focus
      Yes_At    : Rect := (0, 0, 0, 0);
      No_At     : Rect := (0, 0, 0, 0);
      Pointer_X : Integer := -1;
      Pointer_Y : Integer := -1;
   end record;

   procedure Ask (B : in out Box);

   --  Over the whole canvas: Title, the question, and the two buttons.
   procedure Draw
     (B : in out Box; S : in out Style; C : in out Canvas; Title, Question, Yes_Label, No_Label : String);

   --  What E says to the box; it closes when the answer is Yes or No.
   procedure Handle (B : in out Box; E : Event; Said : out Answer);

end Lector.Asking;
