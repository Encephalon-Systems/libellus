with Libellus.UTF8;

package body Lector.Pages is

   use Libellus.Blocks;
   use type Libellus.Code_Point;
   use type Libellus.Inlines.Inline_Id;

   --  Blocks nested deeper than this are not drawn, only said to be there:
   --  by then the column has no width left, and each level takes stack.
   Deepest : constant := 100;

   Code_Face : constant Face := (Body_Size, Mono);

   procedure Prepare (P : in out Page; Pixels : Positive) is
      Heights : constant array (Size) of Positive :=
        [Body_Size => Pixels, Title_1 => Pixels * 7 / 4, Title_2 => Pixels * 11 / 8, Title_3 => Pixels * 9 / 8];
      function Name (K : Cut) return String
      is (case K is
             when Regular     => "Noto Sans",
             when Italic      => "Noto Sans:italic",
             when Bold        => "Noto Sans:bold",
             when Bold_Italic => "Noto Sans:bold:italic",
             when Mono        => "Noto Sans Mono",
             when Mono_Bold   => "Noto Sans Mono:bold");
   begin
      Prepare (P.Looks.all, Pixels);
      for S in Size loop
         for K in Cut loop
            --  Headings are bold throughout.
            if S = Body_Size or else K in Bold | Bold_Italic | Mono_Bold then
               P.Fonts (S, K).Load (Name (K), (if K in Mono | Mono_Bold then Heights (S) * 15 / 16 else Heights (S)));
            end if;
         end loop;
      end loop;
      P.Laid_Width := 0;   --  the fonts changed: lay out again
   end Prepare;

   function Look (P : in out Page) return access Style is (P.Looks);
   function Laid_Width (P : Page) return Natural is (P.Laid_Width);

   procedure Forget_Layout (P : in out Page) is
   begin
      P.Laid_Width := 0;
   end Forget_Layout;
   function Height (P : Page) return Natural is (P.Height);

   ------------------------------------------------------------ the faces

   function Line_Height (P : Page; F : Face) return Positive is (P.Fonts (F.Big, F.Is_A).Line_Height);
   function Ascent (P : Page; F : Face) return Natural is (P.Fonts (F.Big, F.Is_A).Ascent);

   function Measure (P : in out Page; F : Face; S : String) return Natural is
   begin
      return P.Fonts (F.Big, F.Is_A).Width (S);
   end Measure;

   ------------------------------------------------------------ laying out

   procedure Lay_Out (P : in out Page; Source : String; D : Document;
                      Text : Libellus.Inlines.Content; Width : Positive)
   is
      Th   : constant Theme := P.Looks.Look;
      Gap  : constant Positive := Tabula.Widgets.Gap (P.Looks.all);
      Unit : constant Positive := P.Looks.Unit;
      Y    : Natural := Gap;

      procedure Add (I : Mark) is
      begin
         P.Items.Append (I);
      end Add;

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

      ------------------------------------------------ a paragraph's text

      --  How a piece of text looks. Two pieces that look the same and touch
      --  are one mark.
      type Manner is record
         Font  : Face;
         Paint : Color;
         Span  : Boolean := False;
         Link  : Natural := 0;
      end record;

      type Piece is record
         Words : Unbounded_String;
         Look  : Manner;
         Wide  : Natural;
      end record;
      package Piece_Vectors is new Ada.Containers.Vectors (Positive, Piece);

      function To_UTF8 (C : Libellus.Code_Point) return String is
         S : String (1 .. 4) := [others => ' '];
      begin
         Libellus.UTF8.Encode (C, S, 1);
         return S (1 .. Libellus.UTF8.Encoded_Length (C));
      end To_UTF8;

      --  Where N, a link or picture, leads: as the document says it, with
      --  its escapes read.
      function Destination (N : Libellus.Inlines.Inline) return Unbounded_String is
         Raw   : String renames Text.Text (N.Dest_First .. N.Dest_Last);
         Plain : String (1 .. 2 * Raw'Length) := [others => ' '];
         Last  : Natural;
      begin
         if N.Autolink then
            return To_Unbounded_String ((if N.Mail then "mailto:" else "") & Raw);
         end if;
         Libellus.Inlines.Unescape (Raw, Plain, Last);
         return To_Unbounded_String (Plain (1 .. Last));
      end Destination;

      --  The inlines of block Id in a column at X, W wide: words are pieces
      --  of one or more looks (a bold half and a plain one), and a line is
      --  broken at a space, or inside a word only when it alone is too wide.
      procedure Flow (Id : Node_Id; Big : Size; Heavy : Boolean; X : Integer; W : Positive) is
         use Libellus.Inlines;
         Normal   : constant Face := (Big, (if Heavy then Bold else Regular));
         H        : constant Positive := Line_Height (P, Normal);
         Baseline : constant Natural := Ascent (P, Normal);

         Used     : Natural := 0;             --  of the line, in pixels
         Word     : Piece_Vectors.Vector;     --  not placed yet
         Word_W   : Natural := 0;
         Spaces   : Natural := 0;             --  before the word
         Space_As : Manner;
         Fresh    : Boolean := True;          --  nothing on the line yet

         --  S on the line, which has room for it.
         procedure Place (S : String; Look : Manner; Wide : Natural) is
         begin
            if not Fresh then
               declare
                  Before : constant Item_Vectors.Reference_Type := P.Items.Reference (P.Items.Last_Index);
               begin
                  if (Before.Font, Before.Paint, Before.Span, Before.Link) = Look then
                     Append (Before.Words, S);
                     Before.W := Before.W + Wide;
                     Used := Used + Wide;
                     return;
                  end if;
               end;
            end if;
            Add ((Kind => Pages.Text, Font => Look.Font, X => X + Used, Y => Y + Baseline - Ascent (P, Look.Font),
                  W => Wide, H => Line_Height (P, Look.Font), Words => To_Unbounded_String (S),
                  Paint => Look.Paint, Span => Look.Span, Link => Look.Link));
            Used := Used + Wide;
            Fresh := False;
         end Place;

         procedure New_Line is
         begin
            Y := Y + H;
            Used := 0;
            Spaces := 0;
            Fresh := True;
         end New_Line;

         --  A piece too wide for a line of its own, character by character.
         procedure Place_Broken (Q : Piece) is
            S     : constant String := To_String (Q.Words);
            I     : Positive := S'First;
            C     : Libellus.Code_Point;
            Long  : Positive;
         begin
            while I <= S'Last loop
               Libellus.UTF8.Decode (S, I, C, Long);
               declare
                  Letter : constant String := S (I .. I + Long - 1);
                  Wide   : constant Natural := Measure (P, Q.Look.Font, Letter);
               begin
                  if not Fresh and then Used + Wide > W then
                     New_Line;
                  end if;
                  Place (Letter, Q.Look, Wide);
               end;
               I := I + Long;
            end loop;
         end Place_Broken;

         procedure End_Word is
         begin
            if Word.Is_Empty then
               return;
            end if;
            declare
               Blank : constant Natural :=
                 (if Fresh or else Spaces = 0 then 0 else Spaces * Measure (P, Space_As.Font, " "));
            begin
               if not Fresh and then Used + Blank + Word_W > W then
                  New_Line;
               elsif Blank > 0 then
                  Place (String'(1 .. Spaces => ' '), Space_As, Blank);
               end if;
            end;
            for Q of Word loop
               if Word_W <= W then
                  Place (To_String (Q.Words), Q.Look, Q.Wide);
               else
                  Place_Broken (Q);
               end if;
            end loop;
            Word.Clear;
            Word_W := 0;
            Spaces := 0;
         end End_Word;

         procedure Put (S : String; Look : Manner) is
            From : Positive := S'First;
            procedure Take (Last : Natural) is
            begin
               if Last >= From then
                  declare
                     Wide : constant Natural := Measure (P, Look.Font, S (From .. Last));
                  begin
                     Word.Append (Piece'(To_Unbounded_String (S (From .. Last)), Look, Wide));
                     Word_W := Word_W + Wide;
                  end;
               end if;
            end Take;
         begin
            for I in S'Range loop
               if S (I) in ' ' | ASCII.HT | ASCII.LF | ASCII.CR then
                  Take (I - 1);
                  End_Word;
                  From := I + 1;
                  --  Spaces run together, but in a code span each counts.
                  if Spaces = 0 then
                     Spaces := 1;
                     Space_As := Look;
                  elsif Look.Span and then Space_As = Look then
                     Spaces := Spaces + 1;
                  end if;
               end if;
            end loop;
            Take (S'Last);
         end Put;

         Slanted, Thick, Alt : Natural := 0;   --  how many of each are open
         Link     : Natural := 0;
         Link_Node : Inline_Id := No_Inline;    --  the one that set Link

         function Look (Span, Quiet : Boolean := False) return Manner is
            Dark : constant Boolean := Heavy or else Thick > 0;
         begin
            return (Font  => (Big, (if Span or else Quiet then (if Dark then Mono_Bold else Mono)
                                    elsif Dark then (if Slanted > 0 then Bold_Italic else Bold)
                                    else (if Slanted > 0 then Italic else Regular))),
                    Paint => (if Link > 0 then Th.Accent elsif Quiet or else Alt > 0 then Th.Label else Th.Ink),
                    Span  => Span,
                    Link  => Link);
         end Look;

         Root     : constant Inline_Id := (if Id in Text.Root_Of'Range then Text.Root_Of (Id) else No_Inline);
         Cur      : Inline_Id := Root;
         Entering : Boolean := True;
      begin
         --  A walk with no recursion: emphasis can nest as deep as it likes.
         while Cur in Text.Nodes'Range loop
            declare
               N : constant Inline := Text.Nodes (Cur);
            begin
               case N.Kind is
                  when Container => null;
                  when Libellus.Inlines.Text => Put (Text.Text (N.First .. N.Last), Look);
                  when Char =>
                     --  A reference to a space is a space, but one to a no-break space holds.
                     Put (To_UTF8 (N.One) & (if N.Two /= 0 then To_UTF8 (N.Two) else ""), Look);
                  when Soft_Break => Put (" ", Look);
                  when Hard_Break =>
                     End_Word;
                     New_Line;
                  when Code     => Put (Text.Text (N.First .. N.Last), Look (Span => True));
                  when Raw_HTML => Put (Text.Text (N.First .. N.Last), Look (Quiet => True));
                  when Emphasis => Slanted := (if Entering then Slanted + 1 else Slanted - 1);
                  when Strong   => Thick := (if Entering then Thick + 1 else Thick - 1);
                  when Libellus.Inlines.Link | Image =>
                     if Entering then
                        --  A picture in a link leads where the link does.
                        if Link = 0 then
                           P.Links.Append (Destination (N));
                           Link := P.Links.Last_Index;
                           Link_Node := Cur;
                        end if;
                        if N.Kind = Image then
                           Alt := Alt + 1;
                           Put ("[picture" & (if N.First_Child /= No_Inline then ": " else ""), Look);
                        end if;
                     else
                        if N.Kind = Image then
                           Put ("]", Look);
                           Alt := Alt - 1;
                        end if;
                        if Link_Node = Cur then
                           Link := 0;
                           Link_Node := No_Inline;
                        end if;
                     end if;
               end case;
               if Entering and then N.First_Child /= No_Inline then
                  Cur := N.First_Child;
               elsif Entering and then N.Kind in Emphasis | Strong | Libellus.Inlines.Link | Image then
                  Entering := False;   --  empty: leave it next
               elsif Cur = Root then
                  exit;
               elsif N.Next /= No_Inline then
                  Cur := N.Next;
                  Entering := True;
               else
                  Cur := N.Parent;
                  Entering := False;
               end if;
            end;
         end loop;
         End_Word;
         if not Fresh then
            Y := Y + H;
         end if;
      end Flow;

      procedure Blocks_Of (Parent : Node_Id; X : Integer; W : Positive; Tight : Boolean; Depth : Natural);

      procedure One (Id : Node_Id; X : Integer; W : Positive; Tight : Boolean; Depth : Natural) is
         N : constant Node := D.Nodes (Id);
      begin
         case N.Kind is
            when Root | Item =>
               Blocks_Of (Id, X, W, Tight, Depth);
            when Paragraph =>
               --  Nothing but link reference definitions: not shown.
               if Id not in Text.Hidden'Range or else not Text.Hidden (Id) then
                  Flow (Id, Body_Size, Heavy => False, X => X, W => W);
                  Y := Y + (if Tight then Gap / 3 else Gap);
               end if;
            when Heading =>
               declare
                  Big : constant Size := (case N.Level is when 1 => Title_1, when 2 => Title_2, when 3 => Title_3,
                                          when others => Body_Size);
               begin
                  if Y > Gap then
                     Y := Y + Gap / 2;   --  a little more room above a heading
                  end if;
                  Flow (Id, Big, Heavy => True, X => X, W => W);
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
                  H   : constant Positive := Line_Height (P, Code_Face);
                  Box_At : constant Positive := Natural (P.Items.Length) + 1;
               begin
                  Add ((Kind => Box, X => X, Y => Top, W => W, H => 0, Paint => Th.Ground, others => <>));
                  Y := Y + Pad;
                  for K in N.First_Line .. N.Last_Line loop
                     --  Raw HTML is text here, as everywhere in Libellus.
                     Add ((Kind => Pages.Text, Font => Code_Face, X => X + Pad, Y => Y, W => W - 2 * Pad, H => H,
                           Words => To_Unbounded_String (Literal (D.Lines (K))),
                           Paint => (if N.Kind = HTML_Block then Th.Label else Th.Ink), others => <>));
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
                  Blocks_Of (Id, X + Indent, Positive'Max (1, W - Indent), Tight => False, Depth => Depth + 1);
                  Add ((Kind => Fill_Rect, X => X + Unit, Y => Top, W => Unit * 3,
                        H => Natural'Max (Unit, Y - Top - Gap), Paint => Th.Accent, others => <>));
               end;
            when List =>
               declare
                  Indent : constant Positive := Measure (P, (Body_Size, Regular), "000.") + Gap / 2;
                  It     : Node_Id := N.First_Child;
                  Number : Natural := N.Start;
               begin
                  while It /= No_Node loop
                     declare
                        Image  : constant String := Number'Image;
                        Marker : constant String :=
                          (if N.Ordered then Image (Image'First + 1 .. Image'Last) & N.Bullet else "•");
                        Top    : constant Natural := Y;
                        Wide   : constant Natural := Measure (P, (Body_Size, Regular), Marker);
                     begin
                        Add ((Kind => Pages.Text, Font => (Body_Size, Regular), X => X + Indent - Gap / 2 - Wide,
                              Y => Top, W => Indent, H => Line_Height (P, (Body_Size, Regular)),
                              Words => To_Unbounded_String (Marker), Paint => Th.Label, others => <>));
                        Blocks_Of (It, X + Indent, Positive'Max (1, W - Indent), Tight => N.Tight,
                                   Depth => Depth + 1);
                        if Y = Top then
                           Y := Y + Line_Height (P, (Body_Size, Regular));   --  an empty item still takes its line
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

      procedure Blocks_Of (Parent : Node_Id; X : Integer; W : Positive; Tight : Boolean; Depth : Natural) is
         Child : Node_Id := D.Nodes (Parent).First_Child;
         Told  : constant String := "[more, nested too deeply to show]";
      begin
         if Depth > Deepest then
            Add ((Kind => Pages.Text, Font => (Body_Size, Regular), X => X, Y => Y,
                  W => W, H => Line_Height (P, (Body_Size, Regular)),
                  Words => To_Unbounded_String (Told), Paint => Th.Label, others => <>));
            Y := Y + Line_Height (P, (Body_Size, Regular)) + Gap;
            return;
         end if;
         while Child /= No_Node loop
            One (Child, X, W, Tight, Depth);
            Child := D.Nodes (Child).Next;
         end loop;
      end Blocks_Of;

   begin
      P.Items.Clear;
      P.Links.Clear;
      if D.Count >= 1 then
         One (1, Gap * 2, Positive'Max (1, Width - Gap * 4), Tight => False, Depth => 0);
      end if;
      P.Height := Y + Gap;
      P.Laid_Width := Width;
   end Lay_Out;

   function Link_At (P : Page; X, Y : Integer) return String is
   begin
      for I of P.Items loop
         if I.Link > 0 and then X in I.X .. I.X + I.W - 1 and then Y in I.Y .. I.Y + I.H - 1 then
            return To_String (P.Links (I.Link));
         end if;
      end loop;
      return "";
   end Link_At;

   ------------------------------------------------------------ drawing

   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural) is
      Th     : constant Theme := P.Looks.Look;
      Saved  : constant Rect := C.Clip;
      Bottom : constant Integer := Area.Y + Area.Height;
      Unit   : constant Positive := P.Looks.Unit;

      --  The ground of a code span: a third of the way from the page to its lines.
      function Third (A, B : Byte) return Byte is ((A * 2 + B) / 3);
      Span_Ground : constant Color :=
        (Third (Th.Surface.R, Th.Line.R), Third (Th.Surface.G, Th.Line.G), Third (Th.Surface.B, Th.Line.B));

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
                     if I.Span then
                        Paint_Rect (X - Unit, Y, I.W + 2 * Unit, I.H, Span_Ground);
                     end if;
                     P.Fonts (I.Font.Big, I.Font.Is_A).Draw (C, X, Y, To_String (I.Words), I.Paint);
                     if I.Link > 0 then
                        Paint_Rect (X, Y + Ascent (P, I.Font) + 2 * Unit, I.W, Unit, I.Paint);
                     end if;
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
