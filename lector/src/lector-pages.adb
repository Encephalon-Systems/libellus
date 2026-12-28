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

   procedure Set_Theme (P : in out Page; T : Theme) is
   begin
      P.Colours := T;
      P.Laid_Width := 0;   --  the colours are in the laid-out marks
   end Set_Theme;

   procedure Set_Sheets (P : in out Page; Top, Text_Height, Step : Natural) is
   begin
      if Top /= P.Sheet_Top or else Text_Height /= P.Sheet_Text or else Step /= P.Sheet_Step then
         P.Sheet_Top := Top;
         P.Sheet_Text := Text_Height;
         P.Sheet_Step := Step;
         P.Laid_Width := 0;
      end if;
   end Set_Sheets;

   function Sheets (P : Page) return Positive
   is (if P.Sheet_Step = 0 or else P.Height <= P.Sheet_Top then 1
       else (P.Height - P.Sheet_Top - 1) / P.Sheet_Step + 1);

   --  Y, a line H high, moved to the top of the next sheet's text when it
   --  would not fit on its own sheet's.
   function Onto_Sheet (P : Page; Y : Integer; H : Natural) return Integer is
   begin
      if P.Sheet_Step = 0 or else Y < P.Sheet_Top or else H > P.Sheet_Text then
         return Y;
      end if;
      declare
         K        : constant Natural := (Y - P.Sheet_Top) / P.Sheet_Step;
         Text_End : constant Integer := P.Sheet_Top + K * P.Sheet_Step + P.Sheet_Text;
      begin
         return (if Y + H > Text_End then P.Sheet_Top + (K + 1) * P.Sheet_Step else Y);
      end;
   end Onto_Sheet;

   --  Lay the long page onto sheets: the lines (text that overlaps is one
   --  line), top to bottom, each moved down past the gap between two
   --  sheets when it would be cut by it. A box or rule goes down with the
   --  first line at or under its top, and grows over the gaps it crosses.
   procedure Paginate (P : in out Page) is
      type Band is record
         A, B  : Integer := 0;   --  its top and bottom, laid out long
         Shift : Integer := 0;   --  how far it went down
      end record;
      function "<" (L, R : Band) return Boolean is (L.A < R.A);
      package Band_Vectors is new Ada.Containers.Vectors (Positive, Band);
      package Sorting is new Band_Vectors.Generic_Sorting;
      Raw, Rows : Band_Vectors.Vector;
      Shift     : Integer := P.Sheet_Top;

      --  The shift of the last line at or above Y, and of the first at or under it.
      function Shift_Above (Y : Integer) return Integer is
         S : Integer := P.Sheet_Top;
      begin
         for R of Rows loop
            exit when R.A > Y;
            S := R.Shift;
         end loop;
         return S;
      end Shift_Above;
      function Shift_Under (Y : Integer) return Integer is
      begin
         for R of Rows loop
            if R.A >= Y then
               return R.Shift;
            end if;
         end loop;
         return Shift;
      end Shift_Under;
   begin
      if P.Sheet_Step = 0 then
         return;
      end if;
      for I of P.Items loop
         if I.Kind = Text and then I.H > 0 then
            Raw.Append (Band'(I.Y, I.Y + I.H, 0));
         end if;
      end loop;
      Sorting.Sort (Raw);
      for R of Raw loop
         if not Rows.Is_Empty and then R.A < Rows.Last_Element.B then
            Rows (Rows.Last_Index).B := Integer'Max (Rows.Last_Element.B, R.B);
         else
            Rows.Append (R);
         end if;
      end loop;
      for R of Rows loop
         declare
            Y0 : constant Integer := R.A + Shift;
            Y1 : constant Integer := Onto_Sheet (P, Y0, R.B - R.A);
         begin
            Shift := Shift + (Y1 - Y0);
            R.Shift := Shift;
         end;
      end loop;
      for I of P.Items loop
         if I.Kind = Text then
            I.Y := I.Y + Shift_Above (I.Y);
         else
            declare
               Top_Y : constant Integer := I.Y + Shift_Under (I.Y);
               Bot_Y : constant Integer := I.Y + I.H + Shift_Above (I.Y + I.H - 1);
            begin
               I.Y := Top_Y;
               I.H := Natural'Max (I.H, Bot_Y - Top_Y);
            end;
         end if;
      end loop;
      --  The page ends with its last sheet.
      P.Height := P.Height + Shift;
      P.Height := P.Sheet_Top + Sheets (P) * P.Sheet_Step;
   end Paginate;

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
      Th   : constant Theme := P.Colours;
      Gap  : constant Positive := Tabula.Widgets.Gap (P.Looks.all);
      Unit : constant Positive := P.Looks.Unit;
      Y    : Natural := Gap;

      --  Where each byte of the inlines' text was in Source: Libellus
      --  copies a paragraph's or heading's lines to it in order, without
      --  their leading spaces and with a line feed between (Inlines.Read's
      --  Copy). Read again here, and checked byte by byte: what does not
      --  match is not claimed.
      Of_Text : Source_Vectors.Vector;

      procedure Trace_Text is
         Used : Natural := 0;
      begin
         for B in 1 .. D.Count loop
            if D.Nodes (B).Kind in Paragraph | Heading then
               for K in D.Nodes (B).First_Line .. D.Nodes (B).Last_Line loop
                  exit when K not in D.Lines'Range;
                  declare
                     L : constant Line := D.Lines (K);
                     F : Positive := L.First;
                  begin
                     while F <= L.Last and then F in Source'Range and then Source (F) in ' ' | ASCII.HT loop
                        F := F + 1;
                     end loop;
                     if K > D.Nodes (B).First_Line then
                        Used := Used + 1;
                        --  The line feed before this line: where the one before ended.
                        Of_Text.Append (Natural'Max (0, L.First - 1));
                     end if;
                     if L.Last >= F and then F >= Source'First and then L.Last <= Source'Last then
                        for I in F .. L.Last loop
                           Used := Used + 1;
                           Of_Text.Append (I);
                        end loop;
                     end if;
                  end;
               end loop;
            end if;
         end loop;
         for T in 1 .. Natural'Min (Natural (Of_Text.Length), Text.Text_Used) loop
            if Of_Text (T) not in Source'Range
              or else (Source (Of_Text (T)) /= Text.Text (T) and then Text.Text (T) /= ASCII.LF)
            then
               Of_Text (T) := 0;
            end if;
         end loop;
         pragma Unreferenced (Used);
      end Trace_Text;

      function Source_Of (T : Natural) return Natural
      is (if T in 1 .. Natural (Of_Text.Length) and then T <= Text.Text_Used then Of_Text (T) else 0);

      procedure Add (I : Mark) is
         M : Mark := I;
      begin
         if M.Kind = Pages.Text then
            M.From := P.Sources.Last_Index + 1;
            P.Sources.Append (0, Ada.Containers.Count_Type (Length (M.Words)));
         end if;
         P.Items.Append (M);
      end Add;

      --  The last N bytes on the page came from text bytes T, T + 1, ...
      --  (One_Only: only the first did, as a run of spaces shown as one).
      procedure Came_From (N : Natural; T : Natural; One_Only : Boolean := False) is
         Base : constant Natural := P.Sources.Last_Index - N;
      begin
         if T = 0 then
            return;
         end if;
         for K in 1 .. N loop
            exit when One_Only and then K > 1;
            P.Sources.Replace_Element (Base + K, Source_Of (T + K - 1));
         end loop;
      end Came_From;

      --  A code or HTML line as written: its spaces, its text, tabs to the
      --  next stop of four.
      --  Its bytes' places in Source go in Where.
      function Literal (L : Line; Where : in out Source_Vectors.Vector) return String is
         Result : Unbounded_String := To_Unbounded_String (String'(1 .. L.Spaces => ' '));
         Column : Natural := L.Spaces;
      begin
         Where.Append (0, Ada.Containers.Count_Type (L.Spaces));
         for I in L.First .. L.Last loop
            if Source (I) = ASCII.HT then
               Append (Result, String'(1 .. 4 - Column mod 4 => ' '));
               Where.Append (I);
               Where.Append (0, Ada.Containers.Count_Type (4 - Column mod 4 - 1));
               Column := Column + (4 - Column mod 4);
            else
               Append (Result, Source (I));
               Where.Append (I);
               if Character'Pos (Source (I)) not in 16#80# .. 16#BF# then
                  Column := Column + 1;
               end if;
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
         Highlight, Underline, Strike : Boolean := False;
      end record;

      type Piece is record
         Words : Unbounded_String;
         Look  : Manner;
         Wide  : Natural;
         T     : Natural := 0;   --  where its first byte is in the inlines' text, 0 for nowhere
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
         Space_T  : Natural := 0;             --  the first of those spaces, in the text
         Fresh    : Boolean := True;          --  nothing on the line yet

         --  S on the line, which has room for it.
         procedure Place (S : String; Look : Manner; Wide : Natural; T : Natural; One_Only : Boolean := False) is
         begin
            if not Fresh then
               declare
                  Before : constant Item_Vectors.Reference_Type := P.Items.Reference (P.Items.Last_Index);
               begin
                  if (Before.Font, Before.Paint, Before.Span, Before.Link, Before.Highlight, Before.Underline,
                      Before.Strike) = Look
                  then
                     Append (Before.Words, S);
                     Before.W := Before.W + Wide;
                     Used := Used + Wide;
                     P.Sources.Append (0, Ada.Containers.Count_Type (S'Length));
                     Came_From (S'Length, T, One_Only);
                     return;
                  end if;
               end;
            end if;
            Add ((Kind => Pages.Text, Font => Look.Font, X => X + Used, Y => Y + Baseline - Ascent (P, Look.Font),
                  W => Wide, H => Line_Height (P, Look.Font), Words => To_Unbounded_String (S),
                  Paint => Look.Paint, Span => Look.Span, Link => Look.Link, Highlight => Look.Highlight,
                  Underline => Look.Underline, Strike => Look.Strike, From => 1));
            Came_From (S'Length, T, One_Only);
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
                  Place (Letter, Q.Look, Wide, (if Q.T = 0 then 0 else Q.T + (I - S'First)));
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
                  Place (String'(1 .. Spaces => ' '), Space_As, Blank, Space_T, One_Only => True);
               end if;
            end;
            for Q of Word loop
               if Word_W <= W then
                  Place (To_String (Q.Words), Q.Look, Q.Wide, Q.T);
               else
                  Place_Broken (Q);
               end if;
            end loop;
            Word.Clear;
            Word_W := 0;
            Spaces := 0;
         end End_Word;

         --  T: where S's first byte is in the inlines' text, 0 for nowhere.
         procedure Put (S : String; Look : Manner; T : Natural := 0) is
            From : Positive := S'First;
            procedure Take (Last : Natural) is
            begin
               if Last >= From then
                  declare
                     Wide : constant Natural := Measure (P, Look.Font, S (From .. Last));
                  begin
                     Word.Append (Piece'(To_Unbounded_String (S (From .. Last)), Look, Wide,
                                         (if T = 0 then 0 else T + (From - S'First))));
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
                     Space_T := (if T = 0 then 0 else T + (I - S'First));
                  elsif Look.Span and then Space_As = Look then
                     Spaces := Spaces + 1;
                  end if;
               end if;
            end loop;
            Take (S'Last);
         end Put;

         Slanted, Thick, Alt : Natural := 0;   --  how many of each are open
         Marked, Lined, Struck : Natural := 0;   --  <mark>, <u> or <ins>, <s> or <del>

         --  A tag that only formats: open or close it and say so. Only these, written plainly, with no attributes; any
         --  other HTML is shown as text, as always.
         function Formatting (Tag : String) return Boolean is
            T : String := Tag;
         begin
            for Ch of T loop
               if Ch in 'A' .. 'Z' then
                  Ch := Character'Val (Character'Pos (Ch) + 32);
               end if;
            end loop;
            declare
               Closing : constant Boolean := T'Length > 3 and then T (T'First + 1) = '/';
               Name    : constant String :=
                 (if T'Length >= 3 and then T (T'First) = '<' and then T (T'Last) = '>'
                  then T (T'First + (if Closing then 2 else 1) .. T'Last - 1) else "");

               procedure Count (N : in out Natural) is
               begin
                  N := (if Closing then (if N > 0 then N - 1 else 0) else N + 1);
               end Count;
            begin
               if Name = "mark" then
                  Count (Marked);
               elsif Name in "u" | "ins" then
                  Count (Lined);
               elsif Name in "s" | "del" then
                  Count (Struck);
               else
                  return False;
               end if;
               return True;
            end;
         end Formatting;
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
                    Link  => Link,
                    Highlight => Marked > 0,
                    Underline => Lined > 0,
                    Strike    => Struck > 0);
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
                  when Libellus.Inlines.Text => Put (Text.Text (N.First .. N.Last), Look, N.First);
                  when Char =>
                     --  A reference to a space is a space, but one to a no-break space holds.
                     Put (To_UTF8 (N.One) & (if N.Two /= 0 then To_UTF8 (N.Two) else ""), Look);
                  when Soft_Break => Put (" ", Look, (if N.Last >= N.First then N.First else 0));
                  when Hard_Break =>
                     End_Word;
                     New_Line;
                  when Code     => Put (Text.Text (N.First .. N.Last), Look (Span => True), N.First);
                  when Raw_HTML =>
                     if not Formatting (Text.Text (N.First .. N.Last)) then
                        Put (Text.Text (N.First .. N.Last), Look (Quiet => True), N.First);
                     end if;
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
                     declare
                        Where : Source_Vectors.Vector;
                        Shown : constant String := Literal (D.Lines (K), Where);
                     begin
                        --  Raw HTML is text here, as everywhere in Libellus.
                        Add ((Kind => Pages.Text, Font => Code_Face, X => X + Pad, Y => Y, W => W - 2 * Pad, H => H,
                              Words => To_Unbounded_String (Shown),
                              Paint => (if N.Kind = HTML_Block then Th.Label else Th.Ink), others => <>));
                        for K2 in 1 .. Natural'Min (Natural (Where.Length), Shown'Length) loop
                           P.Sources.Replace_Element (P.Items.Last_Element.From + K2 - 1, Where (K2));
                        end loop;
                     end;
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
                  --  How many lists this one is in: bullets are drawn as a
                  --  browser draws them, a disc, in one list a circle, in
                  --  two or more a square.
                  Within : Natural := 0;
                  Up     : Node_Id := N.Parent;
               begin
                  for Steps in 1 .. 1_000 loop
                     exit when Up = No_Node or else Up not in D.Nodes'Range;
                     if D.Nodes (Up).Kind = List then
                        Within := Within + 1;
                     end if;
                     Up := D.Nodes (Up).Parent;
                  end loop;
                  while It /= No_Node loop
                     declare
                        Image  : constant String := Number'Image;
                        Marker : constant String :=
                          (if N.Ordered then Image (Image'First + 1 .. Image'Last) & N.Bullet
                           elsif Within = 0 then "•" elsif Within = 1 then "◦" else "▪");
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
                  if N.Tight and then Within = 0 then   --  a list in an item ends with the item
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
      P.Sources.Clear;
      P.Source := To_Unbounded_String (Source);
      Trace_Text;
      if D.Count >= 1 then
         One (1, Gap * 2, Positive'Max (1, Width - Gap * 4), Tight => False, Depth => 0);
      end if;
      P.Height := Y + Gap;
      Paginate (P);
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

   ------------------------------------------------- the page and its text

   function Is_Continuation (Ch : Character) return Boolean is (Character'Pos (Ch) in 16#80# .. 16#BF#);

   --  The bytes of the character starting at byte J of S.
   function Char_Length (S : String; J : Positive) return Positive is
      K : Positive := J + 1;
   begin
      while K <= S'Last and then Is_Continuation (S (K)) loop
         K := K + 1;
      end loop;
      return K - J;
   end Char_Length;

   function Prefix_Width (P : in out Page; I : Mark; Bytes : Natural) return Natural is
      S : constant String := To_String (I.Words);
   begin
      return (if Bytes = 0 then 0
              else P.Fonts (I.Font.Big, I.Font.Is_A).Width (S (1 .. Natural'Min (Bytes, S'Length))));
   end Prefix_Width;

   function Src (P : Page; I : Mark; J : Positive) return Natural
   is (if I.From + J - 1 <= P.Sources.Last_Index then P.Sources (I.From + J - 1) else 0);

   procedure Caret (P : in out Page; Position : Natural; X, Y : out Integer; H : out Natural; Found : out Boolean) is
      --  The best so far: a character ending at Position, and the last one before it.
      After_Item, Prior_Item : Natural := 0;
      After_Byte, Prior_Byte : Natural := 0;
      Prior_End : Natural := 0;
      Gap : constant Positive := Tabula.Widgets.Gap (P.Looks.all);

      procedure Put_At (Index : Positive; Bytes : Natural) is
         I : constant Mark := P.Items (Index);
      begin
         X := I.X + Prefix_Width (P, I, Bytes);
         Y := I.Y;
         H := I.H;
         Found := True;
      end Put_At;
   begin
      X := Gap * 2;
      Y := Gap + (if P.Sheet_Step > 0 then P.Sheet_Top else 0);
      H := (if P.Fonts (Body_Size, Regular).Line_Height > 0 then P.Fonts (Body_Size, Regular).Line_Height else 16);
      Found := False;
      for Index in P.Items.First_Index .. P.Items.Last_Index loop
         declare
            I : constant Mark := P.Items (Index);
         begin
            if I.Kind = Pages.Text then
               declare
                  S : constant String := To_String (I.Words);
               begin
                  for J in S'Range loop
                     if not Is_Continuation (S (J)) and then Src (P, I, J) > 0 then
                        declare
                           Here : constant Natural := Src (P, I, J);
                           Last : constant Natural := Here + Char_Length (S, J) - 1;
                        begin
                           if Here = Position + 1 then
                              Put_At (Index, J - 1);   --  just before it: the best place
                              return;
                           elsif Last = Position and then After_Item = 0 then
                              After_Item := Index;
                              After_Byte := J + Char_Length (S, J) - 1;
                           elsif Last <= Position and then Last >= Prior_End then
                              Prior_End := Last;
                              Prior_Item := Index;
                              Prior_Byte := J + Char_Length (S, J) - 1;
                           end if;
                        end;
                     end if;
                  end loop;
               end;
            end if;
         end;
      end loop;
      if After_Item > 0 then
         Put_At (After_Item, After_Byte);
      elsif Prior_Item > 0 then
         --  Between blocks (a new paragraph not typed yet): a line under
         --  the last character, when a blank line comes between.
         Put_At (Prior_Item, Prior_Byte);
         declare
            Text_Of : constant String := To_String (P.Source);
            Feeds   : Natural := 0;
         begin
            for K in Prior_End + 1 .. Natural'Min (Position, Text_Of'Last) loop
               if Text_Of (K) = ASCII.LF then
                  Feeds := Feeds + 1;
               end if;
            end loop;
            if Feeds >= 1 then
               X := Gap * 2;
               Y := Onto_Sheet (P, Y + H + (if Feeds >= 2 then Gap else 0), H);
            else
               --  Spaces typed at the end of a line are not shown (the
               --  page is CommonMark's, which drops them), but the cursor
               --  goes past them, so that a space is seen to be typed.
               declare
                  I      : constant Mark := P.Items (Prior_Item);
                  Spaces : Natural := 0;
               begin
                  for K in Prior_End + 1 .. Natural'Min (Position, Text_Of'Last) loop
                     if Text_Of (K) = ' ' then
                        Spaces := Spaces + 1;
                     elsif Text_Of (K) = ASCII.HT then
                        Spaces := Spaces + 4;
                     end if;
                  end loop;
                  if Spaces > 0 then
                     X := X + Spaces * P.Fonts (I.Font.Big, I.Font.Is_A).Width (" ");
                  end if;
               end;
            end if;
         end;
      end if;
   end Caret;

   procedure Nearest (P : Page; Position : Natural; Before : Boolean; First, Last : out Natural;
                      Found : out Boolean) is
   begin
      First := 0;
      Last := 0;
      Found := False;
      for I of P.Items loop
         if I.Kind = Pages.Text then
            declare
               S : constant String := To_String (I.Words);
            begin
               for J in S'Range loop
                  if not Is_Continuation (S (J)) and then Src (P, I, J) > 0 then
                     declare
                        F : constant Natural := Src (P, I, J);
                        L : constant Natural := F + Char_Length (S, J) - 1;
                     begin
                        if Before and then L <= Position and then (not Found or else L > Last) then
                           First := F;
                           Last := L;
                           Found := True;
                        elsif not Before and then F > Position and then (not Found or else F < First) then
                           First := F;
                           Last := L;
                           Found := True;
                        end if;
                     end;
                  end if;
               end loop;
            end;
         end if;
      end loop;
   end Nearest;

   procedure Char_Before (P : Page; Position : Natural; First, Last : out Natural; Found : out Boolean) is
   begin
      Nearest (P, Position, True, First, Last, Found);
   end Char_Before;

   procedure Char_After (P : Page; Position : Natural; First, Last : out Natural; Found : out Boolean) is
   begin
      Nearest (P, Position, False, First, Last, Found);
   end Char_After;

   procedure Position_At (P : in out Page; X, Y : Integer; Position : out Natural; Found : out Boolean) is
      Best      : Natural := 0;
      Best_Away : Long_Long_Integer := Long_Long_Integer'Last;

      function Mapped (I : Mark) return Boolean is
      begin
         for J in 1 .. Length (I.Words) loop
            if Src (P, I, J) > 0 then
               return True;
            end if;
         end loop;
         return False;
      end Mapped;
   begin
      Position := 0;
      Found := False;
      --  The nearest text that came from the source: first up and down, then across.
      for Index in P.Items.First_Index .. P.Items.Last_Index loop
         declare
            I : constant Mark := P.Items (Index);
         begin
            if I.Kind = Pages.Text and then Length (I.Words) > 0 then
               declare
                  Down   : constant Natural :=
                    (if Y < I.Y then I.Y - Y elsif Y >= I.Y + I.H then Y - (I.Y + I.H) + 1 else 0);
                  Across : constant Natural :=
                    (if X < I.X then I.X - X elsif X > I.X + I.W then X - (I.X + I.W) else 0);
                  --  Nearer up and down first; across, the nearer of a row.
                  Away   : constant Long_Long_Integer :=
                    Long_Long_Integer (Down) * 2 ** 32 + Long_Long_Integer (Across);
               begin
                  if Away < Best_Away and then Mapped (I) then
                     Best_Away := Away;
                     Best := Index;
                  end if;
               end;
            end if;
         end;
      end loop;
      if Best = 0 then
         return;
      end if;
      declare
         I      : constant Mark := P.Items (Best);
         S      : constant String := To_String (I.Words);
         Bound  : Natural := 0;            --  bytes before the nearest boundary
         Near   : Natural := Natural'Last;
         J      : Positive := S'First;
      begin
         --  Every boundary between characters, and the nearest.
         loop
            declare
               At_X : constant Natural := I.X + Prefix_Width (P, I, J - 1);
               Away : constant Natural := abs (X - At_X);
            begin
               if Away < Near then
                  Near := Away;
                  Bound := J - 1;
               end if;
            end;
            exit when J > S'Last;
            J := J + Char_Length (S, J);
         end loop;
         --  The source before the character after the boundary, or after
         --  the one before it; else the nearest that has a place.
         if Bound < S'Length and then Src (P, I, Bound + 1) > 0 then
            Position := Src (P, I, Bound + 1) - 1;
            Found := True;
         else
            for K in reverse 1 .. Bound loop
               if not Is_Continuation (S (K)) and then Src (P, I, K) > 0 then
                  Position := Src (P, I, K) + Char_Length (S, K) - 1;
                  Found := True;
                  return;
               end if;
            end loop;
            for K in Bound + 1 .. S'Last loop
               if Src (P, I, K) > 0 then
                  Position := Src (P, I, K) - 1;
                  Found := True;
                  return;
               end if;
            end loop;
         end if;
      end;
   end Position_At;

   ------------------------------------------------------------ drawing

   procedure Draw (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural) is
   begin
      Draw_Editing (P, C, Area, Scroll, 0, 0, 0, Cursor_Shown => False);
   end Draw;

   procedure Draw_Editing
     (P : in out Page; C : in out Canvas; Area : Rect; Scroll : Natural;
      Sel_First, Sel_Last : Natural; Position : Natural; Cursor_Shown : Boolean)
   is
      Th     : constant Theme := P.Colours;
      Saved  : constant Rect := C.Clip;
      Bottom : constant Integer := Area.Y + Area.Height;
      Unit   : constant Positive := P.Looks.Unit;

      --  The ground of a code span: a third of the way from the page to its lines.
      function Third (A, B : Byte) return Byte is ((A * 2 + B) / 3);
      Span_Ground : constant Color :=
        (Third (Th.Surface.R, Th.Line.R), Third (Th.Surface.G, Th.Line.G), Third (Th.Surface.B, Th.Line.B));
      --  A highlighter's ground: the theme's warm colour, dimmed so that
      --  the text on it still reads.
      --  On a light page the highlighter is the warm colour as it is.
      Light : constant Boolean := Natural (Th.Surface.G) > Natural (Th.Ink.G);
      Highlight_Ground : constant Color :=
        (if Light then Th.Warm
         else (Byte (Natural (Th.Warm.R) * 2 / 5), Byte (Natural (Th.Warm.G) * 2 / 5),
               Byte (Natural (Th.Warm.B) * 2 / 5)));

      --  A selection: white letters on the accent's blue, or on navy on a dark page.
      Selection_Ground : constant Color := (if Light then Th.Accent else (40, 62, 100));
      Selected_Ink     : constant Color := (255, 255, 255);
      Sel_Left, Sel_Right : Integer := 0;   --  the selected part of the text being drawn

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
                     Sel_Left := 0;
                     Sel_Right := 0;
                     if I.Span then
                        Paint_Rect (X - Unit, Y, I.W + 2 * Unit, I.H, Span_Ground);
                     end if;
                     if I.Highlight then
                        Paint_Rect (X, Y, I.W, I.H, Highlight_Ground);
                     end if;
                     --  The selected part of it, behind.
                     if Sel_First < Sel_Last then
                        declare
                           S          : constant String := To_String (I.Words);
                           From, Upto : Natural := 0;
                        begin
                           for J in S'Range loop
                              if Src (P, I, J) in Sel_First + 1 .. Sel_Last then
                                 if From = 0 then
                                    From := J;
                                 end if;
                                 Upto := J + (if Is_Continuation (S (J)) then 0 else Char_Length (S, J) - 1);
                              end if;
                           end loop;
                           if From > 0 then
                              declare
                                 Left  : constant Natural := Prefix_Width (P, I, From - 1);
                                 Right : constant Natural := Prefix_Width (P, I, Upto);
                              begin
                                 Paint_Rect (X + Left, Y, Right - Left, I.H, Selection_Ground);
                                 Sel_Left := X + Left;
                                 Sel_Right := X + Right;
                              end;
                           end if;
                        end;
                     end if;
                     P.Fonts (I.Font.Big, I.Font.Is_A).Draw (C, X, Y, To_String (I.Words), I.Paint);
                     --  The selected letters again, white on the selection.
                     if Sel_Right > Sel_Left then
                        declare
                           Lft : constant Integer := Integer'Max (Sel_Left, Area.X);
                           Rgt : constant Integer := Integer'Min (Sel_Right, Area.X + Area.Width);
                           Top : constant Integer := Integer'Max (Y, Area.Y);
                           Bas : constant Integer := Integer'Min (Y + I.H, Bottom);
                        begin
                           if Rgt > Lft and then Bas > Top then
                              C.Set_Clip (Intersection (Intersection (Saved, Area), (Lft, Top, Rgt - Lft, Bas - Top)));
                              P.Fonts (I.Font.Big, I.Font.Is_A).Draw (C, X, Y, To_String (I.Words), Selected_Ink);
                              C.Set_Clip (Intersection (Saved, Area));
                           end if;
                        end;
                     end if;
                     if I.Link > 0 or else I.Underline then
                        Paint_Rect (X, Y + Ascent (P, I.Font) + 2 * Unit, I.W, Unit, I.Paint);
                     end if;
                     if I.Strike then   --  through the middle of a small letter
                        Paint_Rect (X, Y + Ascent (P, I.Font) * 2 / 3, I.W, Unit, I.Paint);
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
      if Cursor_Shown then
         declare
            CX, CY : Integer;
            CH     : Natural;
            Found  : Boolean;
         begin
            Caret (P, Position, CX, CY, CH, Found);
            Paint_Rect (Area.X + CX, Area.Y + CY - Scroll, 2 * Unit, CH, Th.Accent);
         end;
      end if;
      C.Set_Clip (Saved);
   end Draw_Editing;

end Lector.Pages;
