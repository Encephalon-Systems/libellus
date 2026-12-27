with Tabula.Texts;

package body Lector.Pages is

   use Libellus.Blocks;

   procedure Prepare (P : in out Page; Pixels : Positive) is
   begin
      Prepare (P.Looks.all, Pixels);
      P.Title_1.Load ("Noto Sans:bold", Pixels * 7 / 4);
      P.Title_2.Load ("Noto Sans:bold", Pixels * 11 / 8);
      P.Title_3.Load ("Noto Sans:bold", Pixels * 9 / 8);
      P.Code.Load ("Noto Sans Mono", Pixels * 15 / 16);
      P.Laid_Width := 0;   --  the fonts changed: lay out again
   end Prepare;

   function Look (P : in out Page) return access Style is (P.Looks);
   function Laid_Width (P : Page) return Natural is (P.Laid_Width);
   function Height (P : Page) return Natural is (P.Height);

   ------------------------------------------------------------ the faces

   function Line_Height (P : Page; F : Face) return Positive
   is (case F is
          when Plain   => P.Looks.Regular.Line_Height,
          when Strong  => P.Looks.Bold.Line_Height,
          when Title_1 => P.Title_1.Line_Height,
          when Title_2 => P.Title_2.Line_Height,
          when Title_3 => P.Title_3.Line_Height,
          when Code    => P.Code.Line_Height);

   function Measure (P : in out Page; F : Face; S : String) return Natural is
   begin
      case F is
         when Plain   => return P.Looks.Regular.Width (S);
         when Strong  => return P.Looks.Bold.Width (S);
         when Title_1 => return P.Title_1.Width (S);
         when Title_2 => return P.Title_2.Width (S);
         when Title_3 => return P.Title_3.Width (S);
         when Code    => return P.Code.Width (S);
      end case;
   end Measure;

   function Wrap (P : in out Page; F : Face; S : String; W : Positive) return Tabula.Texts.Line_Vectors.Vector is
   begin
      case F is
         when Plain   => return Tabula.Texts.Wrap (P.Looks.Regular, S, W);
         when Strong  => return Tabula.Texts.Wrap (P.Looks.Bold, S, W);
         when Title_1 => return Tabula.Texts.Wrap (P.Title_1, S, W);
         when Title_2 => return Tabula.Texts.Wrap (P.Title_2, S, W);
         when Title_3 => return Tabula.Texts.Wrap (P.Title_3, S, W);
         when Code    => return Tabula.Texts.Wrap (P.Code, S, W);
      end case;
   end Wrap;

   procedure Draw_Text (P : in out Page; F : Face; C : in out Canvas; X, Y : Integer; S : String; Paint : Color) is
   begin
      case F is
         when Plain   => P.Looks.Regular.Draw (C, X, Y, S, Paint);
         when Strong  => P.Looks.Bold.Draw (C, X, Y, S, Paint);
         when Title_1 => P.Title_1.Draw (C, X, Y, S, Paint);
         when Title_2 => P.Title_2.Draw (C, X, Y, S, Paint);
         when Title_3 => P.Title_3.Draw (C, X, Y, S, Paint);
         when Code    => P.Code.Draw (C, X, Y, S, Paint);
      end case;
   end Draw_Text;

   ------------------------------------------------------------ laying out

   procedure Lay_Out (P : in out Page; Source : String; D : Document; Width : Positive) is
      Th   : constant Theme := P.Looks.Look;
      Gap  : constant Positive := Tabula.Widgets.Gap (P.Looks.all);
      Unit : constant Positive := P.Looks.Unit;
      Y    : Natural := Gap;

      procedure Add (I : Mark) is
      begin
         P.Items.Append (I);
      end Add;

      function Is_Blank (Ch : Character) return Boolean is (Ch in ' ' | ASCII.HT);

      --  A paragraph's or heading's lines, each without the spaces at its
      --  ends, joined by spaces (a soft line break shows as a space).
      function Inline_Text (N : Node) return String is
         Result : Unbounded_String;
      begin
         for K in N.First_Line .. N.Last_Line loop
            declare
               L     : constant Line := D.Lines (K);
               First : Positive := L.First;
               Last  : Natural := L.Last;
            begin
               while First <= Last and then Is_Blank (Source (First)) loop
                  First := First + 1;
               end loop;
               while Last >= First and then Is_Blank (Source (Last)) loop
                  Last := Last - 1;
               end loop;
               if Length (Result) > 0 then
                  Append (Result, ' ');
               end if;
               for I in First .. Last loop
                  Append (Result, (if Source (I) = ASCII.HT then ' ' else Source (I)));
               end loop;
            end;
         end loop;
         return To_String (Result);
      end Inline_Text;

      --  A code or HTML line as written: its spaces, its text, tabs to the
      --  next stop of four.
      function Literal (L : Line) return String is
         Result : Unbounded_String := To_Unbounded_String (String'(1 .. L.Spaces => ' '));
         Column : Natural := L.Spaces;
      begin
         for I in L.First .. L.Last loop
            if Source (I) = ASCII.HT then
               Append (Result, String'(1 .. 4 - Column mod 4 => ' '));
               Column := Column + (4 - Column mod 4);
            else
               Append (Result, Source (I));
               Column := Column + 1;
            end if;
         end loop;
         return To_String (Result);
      end Literal;


      procedure Text_Block (F : Face; S : String; X : Integer; W : Positive; Paint : Color) is
         Lines : constant Tabula.Texts.Line_Vectors.Vector := Wrap (P, F, S, W);
         H     : constant Positive := Line_Height (P, F);
      begin
         for L of Lines loop
            Add ((Kind => Text, Font => F, X => X, Y => Y, W => W, H => H,
                  Words => To_Unbounded_String (L), Paint => Paint));
            Y := Y + H;
         end loop;
      end Text_Block;

      procedure Blocks_Of (Parent : Node_Id; X : Integer; W : Positive; Tight : Boolean);

      procedure One (Id : Node_Id; X : Integer; W : Positive; Tight : Boolean) is
         N : constant Node := D.Nodes (Id);
      begin
         case N.Kind is
            when Root | Item =>
               Blocks_Of (Id, X, W, Tight);
            when Paragraph =>
               Text_Block (Plain, Inline_Text (N), X, W, Th.Ink);
               Y := Y + (if Tight then Gap / 3 else Gap);
            when Heading =>
               declare
                  F : constant Face := (case N.Level is when 1 => Title_1, when 2 => Title_2, when 3 => Title_3,
                                        when others => Strong);
               begin
                  if Y > Gap then
                     Y := Y + Gap / 2;   --  a little more room above a heading
                  end if;
                  Text_Block (F, Inline_Text (N), X, W, Th.Ink);
                  if N.Level <= 2 then
                     Y := Y + Unit * 2;
                     Add ((Kind => Fill_Rect, X => X, Y => Y, W => W, H => Unit, Paint => Th.Line, others => <>));
                     Y := Y + Unit;
                  end if;
                  Y := Y + Gap * 3 / 4;
               end;
            when Thematic_Break =>
               Y := Y + Gap / 2;
               Add ((Kind => Fill_Rect, X => X, Y => Y, W => W, H => Unit * 2, Paint => Th.Line, others => <>));
               Y := Y + Unit * 2 + Gap * 3 / 2;
            when Code_Block | HTML_Block =>
               declare
                  Pad : constant Positive := Gap / 2 + 1;
                  Top : constant Natural := Y;
                  H   : constant Positive := Line_Height (P, Code);
                  Box_At : constant Positive := Natural (P.Items.Length) + 1;
               begin
                  Add ((Kind => Box, X => X, Y => Top, W => W, H => 0, Paint => Th.Ground, others => <>));
                  Y := Y + Pad;
                  for K in N.First_Line .. N.Last_Line loop
                     --  Raw HTML is text here, as everywhere in Libellus.
                     Add ((Kind => Text, Font => Code, X => X + Pad, Y => Y, W => W - 2 * Pad, H => H,
                           Words => To_Unbounded_String (Literal (D.Lines (K))),
                           Paint => (if N.Kind = HTML_Block then Th.Label else Th.Ink)));
                     Y := Y + H;
                  end loop;
                  Y := Y + Pad;
                  P.Items.Reference (Box_At).H := Y - Top;   --  the box, now that its height is known
                  Y := Y + (if Tight then Gap / 3 else Gap);
               end;
            when Block_Quote =>
               declare
                  Top    : constant Natural := Y;
                  Indent : constant Positive := Gap * 3 / 2;
               begin
                  Blocks_Of (Id, X + Indent, Positive'Max (1, W - Indent), Tight => False);
                  Add ((Kind => Fill_Rect, X => X + Unit, Y => Top, W => Unit * 3,
                        H => Natural'Max (Unit, Y - Top - Gap), Paint => Th.Accent, others => <>));
               end;
            when List =>
               declare
                  Indent : constant Positive := Measure (P, Plain, "000.") + Gap / 2;
                  It     : Node_Id := N.First_Child;
                  Number : Natural := N.Start;
               begin
                  while It /= No_Node loop
                     declare
                        Image  : constant String := Number'Image;
                        Marker : constant String :=
                          (if N.Ordered then Image (Image'First + 1 .. Image'Last) & N.Bullet else "•");
                        Top    : constant Natural := Y;
                        Wide   : constant Natural := Measure (P, Plain, Marker);
                     begin
                        Add ((Kind => Text, Font => Plain, X => X + Indent - Gap / 2 - Wide,
                              Y => Top, W => Indent, H => Line_Height (P, Plain),
                              Words => To_Unbounded_String (Marker), Paint => Th.Label));
                        Blocks_Of (It, X + Indent, Positive'Max (1, W - Indent), Tight => N.Tight);
                        if Y = Top then
                           Y := Y + Line_Height (P, Plain);   --  an empty item still takes its line
                        end if;
                     end;
                     Number := Number + 1;
                     It := D.Nodes (It).Next;
                  end loop;
                  if N.Tight then
                     Y := Y + Gap * 2 / 3;
                  end if;
               end;
         end case;
      end One;

      procedure Blocks_Of (Parent : Node_Id; X : Integer; W : Positive; Tight : Boolean) is
         Child : Node_Id := D.Nodes (Parent).First_Child;
      begin
         while Child /= No_Node loop
            One (Child, X, W, Tight);
            Child := D.Nodes (Child).Next;
         end loop;
      end Blocks_Of;

   begin
      P.Items.Clear;
      if D.Count >= 1 then
         One (1, Gap * 2, Positive'Max (1, Width - Gap * 4), Tight => False);
      end if;
      P.Height := Y + Gap;
      P.Laid_Width := Width;
   end Lay_Out;

   ------------------------------------------------------------ drawing

   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural) is
      Th     : constant Theme := P.Looks.Look;
      Saved  : constant Rect := C.Clip;
      Bottom : constant Integer := Area.Y + Area.Height;

      --  R on the screen, cut to the area; nothing when none of it shows.
      procedure Paint_Rect (X, Y, W, H : Integer; Paint : Color) is
         Top  : constant Integer := Integer'Max (Y, Area.Y);
         Base : constant Integer := Integer'Min (Y + H, Bottom);
         Lft  : constant Integer := Integer'Max (X, Area.X);
         Rgt  : constant Integer := Integer'Min (X + W, Area.X + Area.Width);
      begin
         if Base > Top and then Rgt > Lft then
            C.Fill ((Lft, Top, Rgt - Lft, Base - Top), Paint);
         end if;
      end Paint_Rect;
   begin
      C.Set_Clip (Intersection (Saved, Area));
      for I of P.Items loop
         declare
            Y : constant Integer := Area.Y + I.Y - Scroll;
            X : constant Integer := Area.X + I.X;
         begin
            if Y + Integer (I.H) >= Area.Y and then Y < Bottom then
               case I.Kind is
                  when Text =>
                     Draw_Text (P, I.Font, C, X, Y, To_String (I.Words), I.Paint);
                  when Fill_Rect =>
                     Paint_Rect (X, Y, I.W, I.H, I.Paint);
                  when Box =>
                     Paint_Rect (X, Y, I.W, I.H, I.Paint);
                     Paint_Rect (X, Y, I.W, P.Looks.Unit, Th.Line);
                     Paint_Rect (X, Y + I.H - P.Looks.Unit, I.W, P.Looks.Unit, Th.Line);
                     Paint_Rect (X, Y, P.Looks.Unit, I.H, Th.Line);
                     Paint_Rect (X + I.W - P.Looks.Unit, Y, P.Looks.Unit, I.H, Th.Line);
               end case;
            end if;
         end;
      end loop;
      C.Set_Clip (Saved);
   end Draw;

end Lector.Pages;
