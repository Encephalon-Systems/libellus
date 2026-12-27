with Libellus.Classes; use Libellus.Classes;

package body Libellus.HTML.Core with SPARK_Mode is

   use Blocks;

   procedure Render (Source : String; D : Blocks.Document; Into : in out Buffer; Pass_Raw_HTML : Boolean) is

      procedure Put (S : String)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
      begin
         if Into.Overflow or else S'Length > Into.Capacity - Into.Last then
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

      --  A paragraph's or heading's text. (Stage 2: the lines without their
      --  leading and trailing spaces and tabs, joined by line breaks and
      --  escaped. Stage 3 reads the inlines.)
      procedure Put_Inline_Text (N : Node)
      with Pre => Into.Last <= Into.Capacity, Post => Into.Last <= Into.Capacity
      is
         First_Out : Boolean := True;
      begin
         for K in N.First_Line .. N.Last_Line loop
            pragma Loop_Invariant (Into.Last <= Into.Capacity);
            if K in D.Lines'Range then
               declare
                  L     : constant Line := D.Lines (K);
                  First : Positive := L.First;
                  Last  : Natural := L.Last;
               begin
                  while First <= Last and then First in Source'Range and then Is_Space_Or_Tab (Source (First)) loop
                     First := First + 1;
                  end loop;
                  while Last >= First and then Last in Source'Range and then Is_Space_Or_Tab (Source (Last)) loop
                     Last := Last - 1;
                  end loop;
                  if not First_Out then
                     Put (ASCII.LF);
                  end if;
                  First_Out := False;
                  Put_Escaped (First, Last);
               end;
            end if;
         end loop;
      end Put_Inline_Text;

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
               else
                  Put ("</li>");
                  Cr;
               end if;
            when Paragraph =>
               if not In_Tight_Item (Id) then
                  if Entering then
                     Cr;
                     Put ("<p>");
                  else
                     Put ("</p>");
                     Cr;
                  end if;
               end if;
               if Entering then
                  Put_Inline_Text (N);
               end if;
            when Heading =>
               if Entering then
                  Cr;
                  Put ("<h");
                  Put_Number (N.Level);
                  Put (">");
                  Put_Inline_Text (N);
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
                     while First <= N.Info_Last and then First in Source'Range
                       and then Is_Space_Or_Tab (Source (First))
                     loop
                        First := First + 1;
                     end loop;
                     Last := First - 1;
                     while Last < N.Info_Last and then Last < Source'Last
                       and then not Is_Space_Or_Tab (Source (Last + 1))
                     loop
                        Last := Last + 1;
                     end loop;
                     if Last >= First then
                        Put (" class=""language-");
                        Put_Escaped (First, Last);
                        Put ("""");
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
      for Step in 1 .. 2 * Natural (D.Count) + 2 loop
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
