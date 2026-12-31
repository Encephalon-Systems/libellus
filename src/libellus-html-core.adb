with Libellus.Classes; use Libellus.Classes;
with Libellus.Pipe_Tables;
with Libellus.UTF8;

package body Libellus.HTML.Core with SPARK_Mode is

   use Blocks;
   use Inlines;

   procedure Render (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer;
                     Pass_Raw_HTML : Boolean)
   is

      --  Room to read Length bytes of a destination, title or info string
      --  into: their references can be longer than they are (an entity of
      --  five bytes stands for six). At the extreme, what does not fit is
      --  left out.
      function Room (Length : Natural) return Natural
      is (if Length <= (Natural'Last - 16) / 2 then 2 * Length + 8 else Natural'Last - 8);

      procedure Put (S : String)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         if S'Length = 0 then
            return;
         elsif Into.Overflow or else S'Length > Into.Capacity - Into.Last then
            Into.Overflow := True;
            return;
         end if;
         Into.Text (Into.Last + 1 .. Into.Last + S'Length) := S;
         Into.Last := Into.Last + S'Length;
      end Put;

      procedure Put (Ch : Character)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         Put ([1 => Ch]);
      end Put;

      --  A line break unless the output is empty or already ends with one.
      procedure Cr
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         if Into.Last > 0 and then Into.Text (Into.Last) /= ASCII.LF then
            Put (ASCII.LF);
         end if;
      end Cr;

      procedure Put_Escaped (Ch : Character)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         case Ch is
            when '&' => Put ("&amp;");
            when '<' => Put ("&lt;");
            when '>' => Put ("&gt;");
            when '"' => Put ("&quot;");
            when others => Put (Ch);
         end case;
      end Put_Escaped;

      --  A code block's language, from the first word of its info string,
      --  with the info string's escapes and references read. In a
      --  subprogram of its own so that Plain's size comes from a parameter
      --  (SPARK sizes nothing by a variable).
      procedure Put_Language (Info : String)
      with Pre  => Into.Last <= Into.Capacity and then Info'Length <= Blocks.Max_Source
                   and then Info'Last < Positive'Last - 2,
           Post => Into.Last <= Into.Capacity
      is
         Plain : String (1 .. Room (Info'Length)) := [others => ' '];
         P     : Natural;
      begin
         Inlines.Unescape (Info, Plain, P);
         Put (" class=""language-");
         for K in 1 .. P loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            Put_Escaped (Plain (K));
         end loop;
         Put ("""");
      end Put_Language;

      procedure Put_Escaped (First : Positive; Last : Natural)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         for I in First .. Last loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            if I in Source'Range then
               Put_Escaped (Source (I));
            end if;
         end loop;
      end Put_Escaped;

      procedure Put_Number (N : Natural)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         Image : constant String := Natural'Image (N);
      begin
         Put (Image (Image'First + 1 .. Image'Last));
      end Put_Number;

      --  A content line as it stands (code, raw HTML): its spaces, its text.
      procedure Put_Line_Text (L : Line; Raw : Boolean)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         for K in 1 .. L.Spaces loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            Put (' ');
         end loop;
         if Raw then
            for I in L.First .. L.Last loop
               pragma Loop_Invariant (Into.Last <= Into.Capacity);
               if I in Source'Range then
                  Put (Source (I));
               end if;
            end loop;
         else
            Put_Escaped (L.First, L.Last);
         end if;
      end Put_Line_Text;

      --  The text of the inlines, from C.Text.
      procedure Put_Text (First : Positive; Last : Natural; Line_Feed_As_Space : Boolean := False)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         for I in First .. Last loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            if I in C.Text'Range then
               case C.Text (I) is
                  when ASCII.NUL => Put (Character'Val (16#EF#) & Character'Val (16#BF#) & Character'Val (16#BD#));
                  when ASCII.LF  => Put (if Line_Feed_As_Space then ' ' else ASCII.LF);
                  when others    => Put_Escaped (C.Text (I));
               end case;
            end if;
         end loop;
      end Put_Text;

      procedure Put_Code_Point (P : Code_Point)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         S : String (1 .. 4) := [others => ' '];
         N : constant Positive := UTF8.Encoded_Length (P);
      begin
         UTF8.Encode (P, S, 1);
         if N = 1 then
            Put_Escaped (S (1));
         else
            Put (S (1 .. N));
         end if;
      end Put_Code_Point;

      --  A link's destination: its escapes and references read, emptied if
      --  it is a scheme that could run or reach the machine (javascript:,
      --  vbscript:, file:, data: but for some images), then percent-encoded
      --  as cmark does and escaped.
      procedure Put_URL (N : Inline)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         Raw   : constant String :=
           (if N.Dest_First in C.Text'Range and then N.Dest_Last <= C.Text'Last
            then C.Text (N.Dest_First .. N.Dest_Last) else "");
         Plain : String (1 .. Room (Raw'Length)) := [others => ' '];
         Last  : Natural;
         Hex   : constant String := "0123456789ABCDEF";

         function Lower (Ch : Character) return Character
         is (if Ch in 'A' .. 'Z' then Character'Val (Character'Pos (Ch) + 32) else Ch);

         function Begins (Prefix : String) return Boolean
         is (Last <= Plain'Last and then Last >= Prefix'Length
             and then (for all K in Prefix'Range => Lower (Plain (K - Prefix'First + 1)) = Prefix (K)));

         function Is_Hex (Ch : Character) return Boolean is (Ch in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');
      begin
         if N.Autolink and then Raw'Length <= Plain'Length then
            Last := Raw'Length;
            Plain (1 .. Last) := Raw;
         elsif Raw'Last < Positive'Last - 2 then
            Inlines.Unescape (Raw, Plain, Last);
         else
            Last := 0;
         end if;
         if N.Mail then
            Put ("mailto:");
         end if;
         if Begins ("javascript:") or else Begins ("vbscript:") or else Begins ("file:")
           or else (Begins ("data:") and then not (Begins ("data:image/png") or else Begins ("data:image/gif")
                                                   or else Begins ("data:image/jpeg")
                                                   or else Begins ("data:image/webp")))
         then
            return;
         end if;
         declare
            I : Positive := 1;
         begin
            while I <= Last loop
               pragma Loop_Invariant (Into.Last <= Into.Capacity and then I >= 1 and then Last <= Plain'Last);
               declare
                  Ch : constant Character := Plain (I);
               begin
                  if Ch = '%' and then Last - I >= 2 and then Is_Hex (Plain (I + 1)) and then Is_Hex (Plain (I + 2))
                  then
                     Put (Plain (I .. I + 2));
                     I := I + 3;
                  else
                     if Is_ASCII_Alphanumeric (Ch)
                       or else Ch in ';' | '/' | '?' | ':' | '@' | '&' | '=' | '+' | '$' | ',' | '-' | '_' | '.'
                                   | '!' | '~' | '*' | ''' | '(' | ')' | '#'
                     then
                        Put_Escaped (Ch);
                     else
                        Put ('%');
                        Put (Hex (Character'Pos (Ch) / 16 + 1));
                        Put (Hex (Character'Pos (Ch) mod 16 + 1));
                     end if;
                     I := I + 1;
                  end if;
               end;
            end loop;
         end;
      end Put_URL;

      procedure Put_Title (N : Inline)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         Raw   : constant String :=
           (if N.Title_First in C.Text'Range and then N.Title_Last <= C.Text'Last
            then C.Text (N.Title_First .. N.Title_Last) else "");
         Plain : String (1 .. Room (Raw'Length)) := [others => ' '];
         Last  : Natural := 0;
      begin
         if Raw'Last < Positive'Last - 2 then
            Inlines.Unescape (Raw, Plain, Last);
         end if;
         for K in 1 .. Last loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            Put_Escaped (Plain (K));
         end loop;
      end Put_Title;

      --  A paragraph's or heading's inlines. Inside an image only their
      --  text is written: it is the image's alt text.
      procedure Put_Inlines (Block : Node_Id)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         Root     : constant Inline_Id := (if Block in C.Root_Of'Range then C.Root_Of (Block) else No_Inline);
         Cur      : Inline_Id;
         Entering : Boolean := True;
         Alt      : Natural := 0;   --  how many images we are inside

         --  In a pipe table: its columns, the row's cells so far, and the
         --  delimiter row (Delim (Delim_At ..) its cells not yet read), from
         --  which each cell takes its alignment.
         Is_Table : constant Boolean := Block in D.Nodes'Range and then D.Nodes (Block).Kind = Pipe_Table;
         Columns  : constant Natural := (if Is_Table then D.Nodes (Block).Columns else 0);
         Column   : Natural := 0;
         Delim    : constant Line :=
           (if Is_Table and then D.Nodes (Block).First_Line < Line_Id'Last
              and then D.Nodes (Block).First_Line + 1 in D.Lines'Range
            then D.Lines (D.Nodes (Block).First_Line + 1) else (Spaces => 0, First => 1, Last => 0));
         Delim_At : Positive := 1;
         In_Head  : Boolean := False;

         --  The next cell's opening tag, with the alignment its column has.
         procedure Open_Cell
         with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
         is
            CF    : Positive;
            CL    : Natural;
            Found : Boolean := False;
            A     : Pipe_Tables.Alignment := Pipe_Tables.None;
         begin
            if Column < Natural'Last then
               Column := Column + 1;
            end if;
            if Delim.First in Source'Range and then Delim.Last <= Source'Last and then Delim_At >= Source'First
              and then Source'Last < Positive'Last
            then
               Pipe_Tables.Next_Cell (Source, Delim.Last, Delim_At, CF, CL, Found);
               if Found then
                  A := Pipe_Tables.Align_Of (Source, CF, CL);
               end if;
            end if;
            Put (if In_Head then "<th" else "<td");
            case A is
               when Pipe_Tables.None   => null;
               when Pipe_Tables.Left   => Put (" align=""left""");
               when Pipe_Tables.Center => Put (" align=""center""");
               when Pipe_Tables.Right  => Put (" align=""right""");
            end case;
            Put (">");
         end Open_Cell;
      begin
         if Root not in C.Nodes'Range then
            return;
         end if;
         Cur := C.Nodes (Root).First_Child;
         --  Each inline is entered and left once.
         for Step in 1 .. (if C.Count <= Inline_Id (Natural'Last / 2 - 2) then 2 * Natural (C.Count) + 2
                           else Natural'Last)
         loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            exit when Cur not in C.Nodes'Range or else Cur = Root;
            declare
               N : constant Inline := C.Nodes (Cur);
            begin
               if Entering then
                  case N.Kind is
                     when Container =>
                        null;
                     when Text =>
                        Put_Text (N.First, N.Last);
                     when Char =>
                        Put_Code_Point (N.One);
                        if N.Two /= 0 then
                           Put_Code_Point (N.Two);
                        end if;
                     when Soft_Break =>
                        Put (ASCII.LF);
                     when Hard_Break =>
                        Put (if Alt > 0 then [1 => ASCII.LF] else "<br />" & ASCII.LF);
                     when Code =>
                        if Alt = 0 then
                           Put ("<code>");
                        end if;
                        Put_Text (N.First, N.Last, Line_Feed_As_Space => True);
                        if Alt = 0 then
                           Put ("</code>");
                        end if;
                     when Emphasis =>
                        if Alt = 0 then
                           Put ("<em>");
                        end if;
                     when Strong =>
                        if Alt = 0 then
                           Put ("<strong>");
                        end if;
                     when Strikethrough =>
                        if Alt = 0 then
                           Put ("<del>");
                        end if;
                     when Link =>
                        if Alt = 0 then
                           Put ("<a href=""");
                           Put_URL (N);
                           Put ("""");
                           if N.Has_Title then
                              Put (" title=""");
                              Put_Title (N);
                              Put ("""");
                           end if;
                           Put (">");
                        end if;
                     when Image =>
                        if Alt = 0 then
                           Put ("<img src=""");
                           Put_URL (N);
                           Put (""" alt=""");
                        end if;
                        Alt := (if Alt < Natural'Last then Alt + 1 else Alt);
                     when Table_Row =>
                        In_Head := N.Prev = No_Inline;
                        if In_Head then
                           Put ("<thead>" & ASCII.LF);
                        elsif N.Prev in C.Nodes'Range and then C.Nodes (N.Prev).Prev = No_Inline then
                           Put ("<tbody>" & ASCII.LF);
                        end if;
                        Put ("<tr>" & ASCII.LF);
                        Column := 0;
                        Delim_At := (if Delim.First in Source'Range and then Delim.Last <= Source'Last
                                       and then Source'Last < Positive'Last
                                     then Pipe_Tables.Row_Start (Source, Delim.First, Delim.Last) else 1);
                     when Table_Cell =>
                        Open_Cell;
                     when Raw_HTML =>
                        --  Safe output, and every alt text, write it as text.
                        if Pass_Raw_HTML and then Alt = 0 then
                           for I in N.First .. N.Last loop
                              pragma Loop_Invariant (Into.Last <= Into.Capacity);
                              if I in C.Text'Range then
                                 Put (C.Text (I));
                              end if;
                           end loop;
                        else
                           Put_Text (N.First, N.Last);
                        end if;
                  end case;
               else
                  case N.Kind is
                     when Emphasis =>
                        if Alt = 0 then
                           Put ("</em>");
                        end if;
                     when Strong =>
                        if Alt = 0 then
                           Put ("</strong>");
                        end if;
                     when Strikethrough =>
                        if Alt = 0 then
                           Put ("</del>");
                        end if;
                     when Link =>
                        if Alt = 0 then
                           Put ("</a>");
                        end if;
                     when Image =>
                        if Alt > 0 then
                           Alt := Alt - 1;
                        end if;
                        if Alt = 0 then
                           Put ("""");
                           if N.Has_Title then
                              Put (" title=""");
                              Put_Title (N);
                              Put ("""");
                           end if;
                           Put (" />");
                        end if;
                     when Table_Cell =>
                        Put (if In_Head then "</th>" & ASCII.LF else "</td>" & ASCII.LF);
                     when Table_Row =>
                        --  A row with fewer cells than the header: empty ones.
                        for Missing in 1 .. (if Column < Columns then Columns - Column else 0) loop
                           pragma Loop_Invariant (Into.Last <= Into.Capacity);
                           Open_Cell;
                           Put ("</td>" & ASCII.LF);
                        end loop;
                        Put ("</tr>" & ASCII.LF);
                        if In_Head then
                           Put ("</thead>" & ASCII.LF);
                        elsif N.Next = No_Inline then
                           Put ("</tbody>" & ASCII.LF);
                        end if;
                     when others =>
                        null;
                  end case;
               end if;
               if Entering and then N.First_Child /= No_Inline then
                  Cur := N.First_Child;
               elsif Entering and then N.Kind in Emphasis | Strong | Link | Image | Table_Row | Table_Cell then
                  Entering := False;   --  empty: leave it next
               elsif N.Next /= No_Inline then
                  Cur := N.Next;
                  Entering := True;
               else
                  Cur := N.Parent;
                  Entering := False;
               end if;
            end;
         end loop;
      end Put_Inlines;

      --  Whether a paragraph is shown without <p>: in a tight list's item.
      function In_Tight_Item (N : Node_Id) return Boolean is
         P : constant Node_Id := (if N in D.Nodes'Range then D.Nodes (N).Parent else No_Node);
         G : constant Node_Id := (if P in D.Nodes'Range then D.Nodes (P).Parent else No_Node);
      begin
         return G in D.Nodes'Range and then D.Nodes (G).Kind = List and then D.Nodes (G).Tight;
      end In_Tight_Item;

      procedure Visit (Id : Node_Id; Entering : Boolean)
      with Pre => Into.Last <= Into.Capacity and then Id in D.Nodes'Range, Post => Into.Last <= Into.Capacity
      is
         N : constant Node := D.Nodes (Id);
      begin
         case N.Kind is
            when Root =>
               null;
            when Block_Quote =>
               Cr;
               Put (if Entering then "<blockquote>" else "</blockquote>");
               Cr;
            when List =>
               Cr;
               if Entering then
                  if N.Ordered then
                     if N.Start /= 1 then
                        Put ("<ol start=""");
                        Put_Number (N.Start);
                        Put (""">");
                     else
                        Put ("<ol>");
                     end if;
                  else
                     Put ("<ul>");
                  end if;
               else
                  Put (if N.Ordered then "</ol>" else "</ul>");
               end if;
               Cr;
            when Item =>
               if Entering then
                  Put ("<li>");
                  --  A task item's checkbox, as cmark-gfm writes it.
                  if Id in C.Task_Of'Range and then C.Task_Of (Id) /= No_Task then
                     Put (if C.Task_Of (Id) = Ticked then "<input type=""checkbox"" checked="""" disabled="""" /> "
                          else "<input type=""checkbox"" disabled="""" /> ");
                  end if;
               else
                  Put ("</li>");
                  Cr;
               end if;
            when Paragraph =>
               if Id in C.Hidden'Range and then C.Hidden (Id) then
                  null;   --  only link reference definitions
               elsif not In_Tight_Item (Id) then
                  if Entering then
                     Cr;
                     Put ("<p>");
                  else
                     Put ("</p>");
                     Cr;
                  end if;
               end if;
               if Entering and then not (Id in C.Hidden'Range and then C.Hidden (Id)) then
                  Put_Inlines (Id);
               end if;
            when Heading =>
               if Entering then
                  Cr;
                  Put ("<h");
                  Put_Number (N.Level);
                  Put (">");
                  Put_Inlines (Id);
               else
                  Put ("</h");
                  Put_Number (N.Level);
                  Put (">");
                  Cr;
               end if;
            when Thematic_Break =>
               if Entering then
                  Cr;
                  Put ("<hr />");
                  Cr;
               end if;
            when Code_Block =>
               if Entering then
                  Cr;
                  Put ("<pre><code");
                  --  The info string's first word names the language.
                  declare
                     First : Positive := N.Info_First;
                     Last  : Natural;
                  begin
                     while First <= N.Info_Last and then First in Source'Range and then First < Positive'Last
                       and then Is_Space_Or_Tab (Source (First))
                     loop
                        First := First + 1;
                     end loop;
                     Last := First - 1;
                     while Last < N.Info_Last and then Last < Source'Last and then Last + 1 >= Source'First
                       and then not Is_Space_Or_Tab (Source (Last + 1))
                     loop
                        Last := Last + 1;
                     end loop;
                     if Last >= First and then First in Source'Range and then Last <= Source'Last
                       and then Last - First < Blocks.Max_Source and then Last < Positive'Last - 2
                     then
                        Put_Language (Source (First .. Last));
                     end if;
                  end;
                  Put (">");
                  for K in N.First_Line .. N.Last_Line loop
                     pragma Loop_Invariant (Into.Last <= Into.Capacity);
                     if K in D.Lines'Range then
                        Put_Line_Text (D.Lines (K), Raw => False);
                        Put (ASCII.LF);
                     end if;
                  end loop;
                  Put ("</code></pre>");
                  Cr;
               end if;
            when Pipe_Table =>
               if Entering then
                  Cr;
                  Put ("<table>" & ASCII.LF);
                  Put_Inlines (Id);
                  Put ("</table>");
                  Cr;
               end if;
            when HTML_Block =>
               if Entering then
                  Cr;
                  for K in N.First_Line .. N.Last_Line loop
                     pragma Loop_Invariant (Into.Last <= Into.Capacity);
                     if K in D.Lines'Range then
                        if K > N.First_Line then
                           Put (ASCII.LF);
                        end if;
                        --  Safe output writes the markup as text.
                        Put_Line_Text (D.Lines (K), Raw => Pass_Raw_HTML);
                     end if;
                  end loop;
                  Cr;
               end if;
         end case;
      end Visit;

      Cur      : Node_Id := 1;
      Entering : Boolean := True;
   begin
      --  Every node is entered and left once: a walk of at most 2 * Count
      --  steps (the bound also ends the walk on a malformed tree).
      for Step in 1 .. (if D.Count <= Node_Id (Natural'Last / 2 - 2) then 2 * Natural (D.Count) + 2
                        else Natural'Last)
      loop
         pragma Loop_Invariant (Into.Last <= Into.Capacity);
         exit when Cur not in D.Nodes'Range or else Cur > D.Count;
         Visit (Cur, Entering);
         if Entering and then D.Nodes (Cur).First_Child /= No_Node then
            Cur := D.Nodes (Cur).First_Child;
         elsif Entering then
            Entering := False;
         elsif Cur = 1 then
            exit;
         elsif D.Nodes (Cur).Next /= No_Node then
            Cur := D.Nodes (Cur).Next;
            Entering := True;
         else
            Cur := D.Nodes (Cur).Parent;
         end if;
      end loop;
   end Render;

end Libellus.HTML.Core;
