with Tabula;

package body Lector.Asking is

   procedure Ask (B : in out Box) is
   begin
      B.Open := True;
      B.On_Yes := False;
   end Ask;

   procedure Draw
     (B : in out Box; S : in out Style; C : in out Canvas; Title, Question, Yes_Label, No_Label : String) is
      All_Of : constant Rect := C.Bounds;
      G      : constant Positive := Gap (S);
      W      : constant Natural := Natural'Min (40 * G, All_Of.Width - 4 * G);
      Button_H : constant Positive := Field_Height (S);
      Yes_W  : constant Positive := Button_Width (S, Yes_Label);
      No_W   : constant Positive := Button_Width (S, No_Label);
      Inside : Rect;
      Lines  : Natural;
   begin
      if not B.Open or else W < 10 * G or else All_Of.Height < 12 * G then
         return;
      end if;
      --  How tall the question is at this width: drawn once out of sight.
      declare
         Trial : Canvas;
      begin
         Trial.Resize (W, 2 * G);
         Lines := Paragraph (S, Trial, (0, 0, W - 4 * G, 2 * G), Question, S.Look.Ink);
      end;
      declare
         Text_H : constant Natural := Lines * S.Regular.Line_Height;
         H      : constant Natural := Bar_Height (S) + Text_H + Button_H + 4 * G;
         Area   : constant Rect := ((All_Of.Width - W) / 2, Natural'Max (0, (All_Of.Height - H) / 2), W, H);
         function State (R : Rect; Focus : Boolean) return Button_State is
           (if Focus then Pressed
            elsif B.Pointer_X >= 0 and then B.Pointer_Y >= 0 and then Contains (R, B.Pointer_X, B.Pointer_Y)
            then Hovered else Idle);
      begin
         C.Fill (Area, S.Look.Surface);
         Panel (S, C, Area, Title, Inside, Focused => True);
         Lines := Paragraph (S, C, (Inside.X + G, Inside.Y + G, W - 4 * G, Text_H),
                             Question, S.Look.Ink);
         B.Yes_At := (Inside.X + Inside.Width - G - Yes_W, Inside.Y + Inside.Height - G - Button_H, Yes_W, Button_H);
         B.No_At := (B.Yes_At.X - G - No_W, B.Yes_At.Y, No_W, Button_H);
         Button (S, C, B.No_At, No_Label, State (B.No_At, not B.On_Yes));
         Button (S, C, B.Yes_At, Yes_Label, State (B.Yes_At, B.On_Yes));
      end;
   end Draw;

   procedure Handle (B : in out Box; E : Event; Said : out Answer) is
   begin
      Said := None;
      if not B.Open then
         return;
      end if;
      case E.Kind is
         when Pointer_Moved =>
            B.Pointer_X := E.X;
            B.Pointer_Y := E.Y;
         when Button_Down =>
            if Contains (B.Yes_At, E.X, E.Y) then
               Said := Yes;
            elsif Contains (B.No_At, E.X, E.Y) then
               Said := No;
            end if;
         when Key_Press =>
            case E.Pressed is
               when Tab | Left | Right => B.On_Yes := not B.On_Yes;
               when Enter => Said := (if B.On_Yes then Yes else No);
               when Escape => Said := No;
               when others => null;
            end case;
         when others => null;
      end case;
      if Said /= None then
         B.Open := False;
      end if;
   end Handle;

end Lector.Asking;
