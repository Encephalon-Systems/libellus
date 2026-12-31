with Libellus.Classes; use Libellus.Classes;
with Libellus.Link_Syntax;
with Libellus.Pipe_Tables;
with Libellus.Tags;

package body Libellus.Blocks with SPARK_Mode is

   Code_Indent : constant := 4;

   function Can_Contain (Parent, Child : Block_Kind) return Boolean
   is (case Parent is
          when Root | Block_Quote | Item => Child /= Item,
          when List => Child = Item,
          when others => False);

   function Accepts_Lines (K : Block_Kind) return Boolean is (K in Paragraph | Code_Block | HTML_Block | Pipe_Table);

   procedure Parse (Source : String; D : in out Document; Tables : Boolean := True) is

      --  The line being read: Source (Line_First .. Line_Last), its line
      --  ending excluded. Positions past Line_Last read as NUL.
      Line_First : Positive := 1;
      Line_Last  : Natural := 0;
      Line_No    : Natural := 0;

      Offset        : Positive := 1;
      Column        : Natural := 0;
      Next_Nonspace : Positive := 1;
      Next_Column   : Natural := 0;
      Indent        : Natural := 0;
      Indented      : Boolean := False;
      Blank         : Boolean := False;
      Partial_Tab   : Boolean := False;

      Tip          : Node_Id := 1;
      Old_Tip      : Node_Id := 1;
      Last_Matched : Node_Id := 1;
      All_Closed   : Boolean := True;
      Stopped      : Boolean := False;   --  out of room: read no further
      Opened_Table : Boolean := False;   --  this line began a pipe table

      function Peek (I : Positive) return Character
      is (if I in Line_First .. Line_Last and then I in Source'Range then Source (I) else ASCII.NUL);

      function Room return Boolean is (D.Count < D.Max_Nodes);

      --  What the parse keeps true (for the proof). Links only point
      --  forward: a node's children and next sibling come after it in the
      --  array and its parent before it, so every walk along them ends.
      function Linked_Node (K : Node_Id) return Boolean is
        (D.Nodes (K).Parent < K
         and then (K = 1 or else D.Nodes (K).Parent >= 1)
         and then (D.Nodes (K).First_Child = No_Node or else D.Nodes (K).First_Child in K + 1 .. D.Count)
         and then (D.Nodes (K).Last_Child = No_Node or else D.Nodes (K).Last_Child in K + 1 .. D.Count)
         and then (D.Nodes (K).Next = No_Node or else D.Nodes (K).Next in K + 1 .. D.Count)
         and then D.Nodes (K).First_Line >= 1 and then D.Nodes (K).First_Line <= D.Used + 1
         and then D.Nodes (K).Last_Line <= D.Used)
      with Ghost,
           Pre => D.Max_Nodes < Node_Id'Last and then D.Max_Lines < Line_Id'Last
                  and then D.Count <= D.Max_Nodes and then D.Used <= D.Max_Lines and then K in 1 .. D.Count;

      function Sound return Boolean is
        (Source'Length <= Max_Source and then Source'Last <= Positive'Last - Max_Source
         and then D.Max_Nodes < Node_Id'Last and then D.Max_Lines < Line_Id'Last
         and then D.Count in 1 .. D.Max_Nodes and then D.Used <= D.Max_Lines
         and then Line_First >= Source'First and then Line_Last <= Source'Last and then Line_Last >= Line_First - 1
         and then Offset >= Source'First and then Offset <= Source'Last + 2
         and then Next_Nonspace >= Source'First and then Next_Nonspace <= Source'Last + 2
         and then (if Partial_Tab then Offset <= Line_Last)
         and then Tip <= D.Count and then Old_Tip <= D.Count and then Last_Matched <= D.Count
         and then (for all K in 1 .. D.Used =>
                     D.Lines (K).First >= Source'First and then D.Lines (K).Last <= Source'Last)
         and then (for all K in 1 .. D.Count => Linked_Node (K)))
      with Ghost;

      --  Whether the tip is a block of that kind (there is always a tip while
      --  lines are read; when there is none, it is of no kind).
      function Tip_Is (K : Block_Kind) return Boolean
      is (Tip in 1 .. D.Count and then D.Count <= D.Max_Nodes and then D.Nodes (Tip).Kind = K);

      procedure Find_Next_Nonspace
      with Pre => Sound, Post => Sound and then Next_Column >= Column and then Next_Nonspace >= Offset
      is
         I    : Positive := Offset;
         Cols : Natural := Column;
      begin
         while I <= Line_Last and then I in Source'Range and then Is_Space_Or_Tab (Source (I)) loop
            pragma Loop_Invariant (I >= Offset and then I <= Line_Last and then Cols >= Column);
            pragma Loop_Variant (Increases => I);
            exit when Cols > Natural'Last - 8 or else I = Positive'Last;
            if Source (I) = ' ' then
               Cols := Cols + 1;
            else
               Cols := Cols + (4 - Cols mod 4);
            end if;
            I := I + 1;
         end loop;
         Blank := Peek (I) = ASCII.NUL;
         Next_Nonspace := I;
         Next_Column := Cols;
         Indent := Next_Column - Column;
         Indented := Indent >= Code_Indent;
      end Find_Next_Nonspace;

      procedure Advance_Next_Nonspace
      with Pre => Sound, Post => Sound
      is
      begin
         Offset := Next_Nonspace;
         Column := Next_Column;
         Partial_Tab := False;
      end Advance_Next_Nonspace;

      --  Forward Count characters or (Columns) columns; a tab may be used
      --  only in part.
      procedure Advance_Offset (Count : Natural; Columns : Boolean)
      with Pre  => Sound,
           Post => Sound and then Column >= Column'Old and then Offset >= Offset'Old
      is
         N : Natural := Count;
      begin
         while N > 0 and then Offset <= Line_Last and then Offset in Source'Range loop
            pragma Loop_Invariant (Sound and then Column >= Column'Loop_Entry and then Offset >= Offset'Loop_Entry);
            pragma Loop_Variant (Decreases => N);
            exit when Column > Natural'Last - 8 or else Offset = Positive'Last;
            if Source (Offset) = ASCII.HT then
               declare
                  To_Tab : constant Natural := 4 - Column mod 4;
               begin
                  if Columns then
                     Partial_Tab := To_Tab > N;
                     declare
                        Step : constant Natural := Natural'Min (N, To_Tab);
                     begin
                        Column := Column + Step;
                        if not Partial_Tab then
                           Offset := Offset + 1;
                        end if;
                        N := N - Step;
                     end;
                  else
                     Partial_Tab := False;
                     Column := Column + To_Tab;
                     Offset := Offset + 1;
                     N := N - 1;
                  end if;
               end;
            else
               Partial_Tab := False;
               Offset := Offset + 1;
               Column := Column + 1;
               N := N - 1;
            end if;
         end loop;
      end Advance_Offset;

      --  Close Block on line Last_Line_No, and make its parent the tip.
      procedure Finalize (Block : Node_Id; End_Line : Natural)
      with Pre  => Sound and then Block in 1 .. D.Count,
           Post => Sound and then Tip < Block and then D.Count = D.Count'Old and then D.Used = D.Used'Old;

      --  A new last child of the tip, closing blocks until one can hold it.
      procedure Add_Child (Kind : Block_Kind; Child : out Node_Id)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then D.Used = D.Used'Old
                   and then (if Stopped'Old then Stopped)
                   and then (if not Stopped
                             then D.Count = D.Count'Old + 1 and then Child = D.Count and then Tip = Child)
      is
      begin
         Child := No_Node;
         while Tip /= No_Node and then Tip in D.Nodes'Range and then not Can_Contain (D.Nodes (Tip).Kind, Kind)
         loop
            pragma Loop_Invariant (Sound and then D.Count = D.Count'Loop_Entry and then D.Used = D.Used'Loop_Entry
                                   and then Stopped = Stopped'Loop_Entry);
            pragma Loop_Variant (Decreases => Tip);
            Finalize (Tip, Line_No - 1);
         end loop;
         if Tip = No_Node or else not Room then
            D.Result := Out_Of_Nodes;
            Stopped := True;
            return;
         end if;
         D.Count := D.Count + 1;
         Child := D.Count;
         D.Nodes (Child) := (Kind => Kind, Parent => Tip, Start_Line => Line_No, End_Line => Line_No, others => <>);
         if D.Nodes (Tip).Last_Child = No_Node then
            D.Nodes (Tip).First_Child := Child;
         else
            D.Nodes (D.Nodes (Tip).Last_Child).Next := Child;
         end if;
         D.Nodes (Tip).Last_Child := Child;
         Tip := Child;
      end Add_Child;

      procedure Close_Unmatched
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count = D.Count'Old and then D.Used = D.Used'Old and then Stopped = Stopped'Old
      is
      begin
         if not All_Closed then
            while Old_Tip /= Last_Matched and then Old_Tip /= No_Node loop
               pragma Loop_Invariant (Sound and then D.Count = D.Count'Loop_Entry and then D.Used = D.Used'Loop_Entry);
               pragma Loop_Variant (Decreases => Old_Tip);
               declare
                  Parent : constant Node_Id := D.Nodes (Old_Tip).Parent;
               begin
                  Finalize (Old_Tip, Line_No - 1);
                  Old_Tip := Parent;
               end;
            end loop;
            All_Closed := True;
         end if;
      end Close_Unmatched;

      --  The line from Offset up to To, as a content line of the tip.
      procedure Add_Line (To : Natural)
      with Pre  => Sound and then To <= Source'Last,
           Post => Sound and then D.Count = D.Count'Old and then (if Stopped'Old then Stopped)
      is
         Spaces : Natural := 0;
      begin
         if Tip = No_Node then
            return;   --  never: while lines are read the document is open
         end if;
         if Partial_Tab then
            Offset := Offset + 1;
            Spaces := 4 - Column mod 4;
            Partial_Tab := False;
         end if;
         if D.Used >= D.Max_Lines then
            D.Result := Out_Of_Lines;
            Stopped := True;
            return;
         end if;
         D.Used := D.Used + 1;
         D.Lines (D.Used) := (Spaces => Spaces, First => Offset, Last => To);
         if D.Nodes (Tip).Last_Line < D.Nodes (Tip).First_Line then
            D.Nodes (Tip).First_Line := D.Used;
         end if;
         D.Nodes (Tip).Last_Line := D.Used;
      end Add_Line;

      --  A content line holds nothing but spaces and tabs.
      function Blank_Line (L : Line) return Boolean
      is (for all I in L.First .. L.Last => I not in Source'Range or else Is_Space_Or_Tab (Source (I)));

      --  The block, or (through lists and items) its last descendant, took
      --  a blank line last.
      function Ends_With_Blank_Line (Block : Node_Id) return Boolean
      with Pre => Sound
      is
         Cur : Node_Id := Block;
      begin
         for Step in 1 .. D.Count loop
            exit when Cur not in D.Nodes'Range;
            if D.Nodes (Cur).Last_Line_Blank then
               return True;
            end if;
            exit when D.Nodes (Cur).Kind not in List | Item;
            Cur := D.Nodes (Cur).Last_Child;
         end loop;
         return False;
      end Ends_With_Blank_Line;

      procedure Finalize (Block : Node_Id; End_Line : Natural) is
         N : Node renames D.Nodes (Block);
      begin
         N.Open := False;
         N.End_Line := End_Line;
         case N.Kind is
            when Item =>
               N.End_Line := (if N.Last_Child /= No_Node then D.Nodes (N.Last_Child).End_Line else N.Start_Line);
            when Code_Block =>
               if N.Fenced then
                  --  The first content line is the rest of the fence's line:
                  --  the info string.
                  if N.First_Line <= N.Last_Line then
                     N.Info_First := D.Lines (N.First_Line).First;
                     N.Info_Last := D.Lines (N.First_Line).Last;
                     N.First_Line := N.First_Line + 1;
                  end if;
               else
                  --  Indented: no trailing blank lines.
                  while N.Last_Line >= N.First_Line and then Blank_Line (D.Lines (N.Last_Line)) loop
                     pragma Loop_Invariant (Sound);
                     pragma Loop_Variant (Decreases => N.Last_Line);
                     N.Last_Line := N.Last_Line - 1;
                  end loop;
               end if;
            when List =>
               declare
                  It : Node_Id := N.First_Child;
               begin
                  Items :
                  while It /= No_Node loop
                     pragma Loop_Invariant (Sound and then It in 1 .. D.Count);
                     pragma Loop_Variant (Increases => It);
                     if D.Nodes (It).Last_Line_Blank and then D.Nodes (It).Next /= No_Node then
                        N.Tight := False;
                        exit Items;
                     end if;
                     declare
                        Sub : Node_Id := D.Nodes (It).First_Child;
                     begin
                        while Sub /= No_Node loop
                           pragma Loop_Invariant (Sound and then It in 1 .. D.Count and then Sub in 1 .. D.Count);
                           pragma Loop_Variant (Increases => Sub);
                           if (D.Nodes (It).Next /= No_Node or else D.Nodes (Sub).Next /= No_Node)
                             and then Ends_With_Blank_Line (Sub)
                           then
                              N.Tight := False;
                              exit Items;
                           end if;
                           Sub := D.Nodes (Sub).Next;
                        end loop;
                     end;
                     It := D.Nodes (It).Next;
                  end loop Items;
               end;
            when others =>
               null;
         end case;
         Tip := N.Parent;
      end Finalize;

      ------------------------------------------------- continuing a block

      type Continuation is (Matched, Failed, Consumed);

      function Closing_Fence_Length (C : Node) return Natural is
         I : Positive := Next_Nonspace;
         N : Natural := 0;
      begin
         if Indent > 3 or else Peek (I) /= C.Fence_Char then
            return 0;
         end if;
         while Peek (I) = C.Fence_Char and then I < Positive'Last and then N < Natural'Last loop
            pragma Loop_Variant (Increases => I);
            N := N + 1;
            I := I + 1;
         end loop;
         while Is_Space_Or_Tab (Peek (I)) and then I < Positive'Last loop
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
         return (if Peek (I) = ASCII.NUL and then N >= 3 then N else 0);
      end Closing_Fence_Length;

      procedure Continue (Block : Node_Id; Result : out Continuation)
      with Pre  => Sound and then Block in 1 .. D.Count,
           Post => Sound and then D.Count = D.Count'Old and then D.Used = D.Used'Old
      is
         C : constant Node := D.Nodes (Block);
      begin
         Result := Matched;
         case C.Kind is
            when Root | List =>
               null;
            when Block_Quote =>
               if not Indented and then Peek (Next_Nonspace) = '>' then
                  Advance_Next_Nonspace;
                  Advance_Offset (1, False);
                  if Is_Space_Or_Tab (Peek (Offset)) then
                     Advance_Offset (1, True);
                  end if;
               else
                  Result := Failed;
               end if;
            when Item =>
               if Blank then
                  if C.First_Child = No_Node then
                     Result := Failed;   --  an item can begin with at most one blank line
                  else
                     Advance_Next_Nonspace;
                  end if;
               elsif C.Padding <= Indent and then C.Marker_Offset <= Indent - C.Padding then
                  Advance_Offset (C.Marker_Offset + C.Padding, True);
               else
                  Result := Failed;
               end if;
            when Heading | Thematic_Break =>
               Result := Failed;
            when Code_Block =>
               if C.Fenced then
                  declare
                     Closing : constant Natural := Closing_Fence_Length (C);
                  begin
                     if Closing >= C.Fence_Length and then Closing > 0 then
                        Finalize (Block, Line_No);
                        Result := Consumed;
                     else
                        declare
                           K : Natural := C.Fence_Offset;
                        begin
                           while K > 0 and then Is_Space_Or_Tab (Peek (Offset)) loop
                              pragma Loop_Invariant (Sound);
                              pragma Loop_Variant (Decreases => K);
                              Advance_Offset (1, True);
                              K := K - 1;
                           end loop;
                        end;
                     end if;
                  end;
               elsif Indent >= Code_Indent then
                  Advance_Offset (Code_Indent, True);
               elsif Blank then
                  Advance_Next_Nonspace;
               else
                  Result := Failed;
               end if;
            when HTML_Block =>
               if Blank and then C.HTML_Kind in 6 | 7 then
                  Result := Failed;
               end if;
            when Paragraph =>
               if Blank then
                  Result := Failed;
               end if;
            when Pipe_Table =>
               --  A row has a cell at least (cmark-gfm): "|" alone ends it.
               if Blank or else Next_Nonspace not in Source'Range or else Next_Nonspace > Line_Last
                 or else C.Filled > Max_Filled_Cells
                 or else Pipe_Tables.Cell_Count (Source, Next_Nonspace, Line_Last) = 0
               then
                  Result := Failed;
               end if;
         end case;
      end Continue;

      ------------------------------------------------- starting a block

      type Start is (None, Opened_Container, Opened_Leaf);

      procedure Block_Quote_Start (Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         Child : Node_Id;
      begin
         Result := None;
         if not Indented and then Peek (Next_Nonspace) = '>' then
            Advance_Next_Nonspace;
            Advance_Offset (1, False);
            if Is_Space_Or_Tab (Peek (Offset)) then
               Advance_Offset (1, True);
            end if;
            Close_Unmatched;
            Add_Child (Block_Quote, Child);
            Result := Opened_Container;
         end if;
      end Block_Quote_Start;

      procedure ATX_Heading_Start (Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         I     : Positive := Next_Nonspace;
         Level : Natural := 0;
         Child : Node_Id;
      begin
         Result := None;
         if Indented then
            return;
         end if;
         while Peek (I) = '#' and then Level < 7 and then I < Positive'Last loop
            pragma Loop_Variant (Increases => I);
            Level := Level + 1;
            I := I + 1;
         end loop;
         if Level not in 1 .. 6 or else not (Peek (I) = ASCII.NUL or else Is_Space_Or_Tab (Peek (I))) then
            return;
         end if;
         Advance_Next_Nonspace;
         Advance_Offset (Level, False);
         Close_Unmatched;
         Add_Child (Heading, Child);
         if Stopped then
            return;
         end if;
         D.Nodes (Child).Level := Level;
         --  The content: the rest of the line without its leading and
         --  trailing spaces and tabs and an optional closing run of '#'.
         declare
            First : Positive := Offset;
            Last  : Natural := Line_Last;
         begin
            while First <= Last and then Is_Space_Or_Tab (Source (First)) loop
               pragma Loop_Invariant (First >= Offset and then Last = Line_Last);
               pragma Loop_Variant (Increases => First);
               First := First + 1;
            end loop;
            while Last >= First and then Is_Space_Or_Tab (Source (Last)) loop
               pragma Loop_Invariant (First >= Offset and then Last <= Line_Last);
               pragma Loop_Variant (Decreases => Last);
               Last := Last - 1;
            end loop;
            declare
               H : Natural := Last;
            begin
               while H >= First and then Source (H) = '#' loop
                  pragma Loop_Invariant (H <= Last);
                  pragma Loop_Variant (Decreases => H);
                  H := H - 1;
               end loop;
               if H < First then
                  Last := Natural'Min (First - 1, Line_Last);   --  only '#': empty
               elsif H < Last and then Is_Space_Or_Tab (Source (H)) then
                  Last := H;
                  while Last >= First and then Is_Space_Or_Tab (Source (Last)) loop
                     pragma Loop_Invariant (First >= Offset and then Last <= Line_Last);
                     pragma Loop_Variant (Decreases => Last);
                     Last := Last - 1;
                  end loop;
               end if;
            end;
            Offset := First;
            Partial_Tab := False;
            Add_Line (To => Last);
         end;
         Offset := Line_Last + 1;
         Partial_Tab := False;
         Result := Opened_Leaf;
      end ATX_Heading_Start;

      procedure Fenced_Code_Start (Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         I     : Positive := Next_Nonspace;
         Ch    : constant Character := Peek (Next_Nonspace);
         Count : Natural := 0;
         Child : Node_Id;
      begin
         Result := None;
         if Indented or else Ch not in '`' | '~' then
            return;
         end if;
         while Peek (I) = Ch and then I < Positive'Last and then Count < Natural'Last loop
            pragma Loop_Variant (Increases => I);
            Count := Count + 1;
            I := I + 1;
         end loop;
         if Count < 3 then
            return;
         end if;
         if Ch = '`' then
            for J in I .. Line_Last loop
               if J in Source'Range and then Source (J) = '`' then
                  return;   --  a backtick fence's info string has no backtick
               end if;
            end loop;
         end if;
         Close_Unmatched;
         Add_Child (Code_Block, Child);
         if Stopped then
            return;
         end if;
         D.Nodes (Child).Fenced := True;
         D.Nodes (Child).Fence_Char := Ch;
         D.Nodes (Child).Fence_Length := Count;
         D.Nodes (Child).Fence_Offset := Indent;
         Advance_Next_Nonspace;
         Advance_Offset (Count, False);
         Result := Opened_Leaf;
      end Fenced_Code_Start;

      procedure HTML_Block_Start (Container_Kind : Block_Kind; Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         Kind  : Natural;
         Child : Node_Id;
      begin
         Result := None;
         if Indented or else Peek (Next_Nonspace) /= '<' or else Next_Nonspace > Line_Last then
            return;
         end if;
         Kind := Tags.Block_Start
           (Source, Next_Nonspace, Line_Last,
            --  Type 7 cannot interrupt a paragraph whose containers all
            --  matched this line; on a line that would be lazy it may, as
            --  cmark (and so GitHub) has it, where commonmark.js keeps the
            --  line in the paragraph: "> a" then "<b>" is a quote and an
            --  HTML block.
            Can_Seven => Container_Kind /= Paragraph);
         if Kind = 0 then
            return;
         end if;
         Close_Unmatched;
         Add_Child (HTML_Block, Child);
         if Stopped then
            return;
         end if;
         D.Nodes (Child).HTML_Kind := Kind;
         --  The offset stays: leading spaces are part of the block.
         Result := Opened_Leaf;
      end HTML_Block_Start;

      --  Whether a paragraph's lines are all link reference definitions.
      function Only_Definitions (N : Node) return Boolean
      with Pre => Sound and then N.First_Line >= 1 and then N.Last_Line <= D.Used
      is

         --  The lines as the inline parser sees them, in a buffer of Room
         --  characters: their text lies within one span of the source.
         function Read_All (Room : Natural) return Boolean
         with Pre => Sound and then N.First_Line >= 1 and then N.Last_Line <= D.Used and then Room <= Max_Source;

         function Read_All (Room : Natural) return Boolean is
            Text : String (1 .. Room + 1) := [others => ' '];
            Used : Natural := 0;
            I    : Positive := 1;
            Def  : Link_Syntax.Definition;
            Ok   : Boolean;
         begin
            --  Without the spaces and tabs that begin each, joined by line feeds.
            for K in N.First_Line .. N.Last_Line loop
               declare
                  F : Positive := D.Lines (K).First;
               begin
                  while F <= D.Lines (K).Last and then Is_Space_Or_Tab (Source (F)) loop
                     pragma Loop_Invariant (F >= D.Lines (K).First);
                     pragma Loop_Variant (Increases => F);
                     F := F + 1;
                  end loop;
                  if K > N.First_Line and then Used < Text'Last then
                     Used := Used + 1;
                     Text (Used) := ASCII.LF;
                  end if;
                  for J in F .. D.Lines (K).Last loop
                     pragma Loop_Invariant (Used <= Text'Last);
                     exit when Used >= Text'Last;
                     Used := Used + 1;
                     Text (Used) := Source (J);
                  end loop;
               end;
               pragma Loop_Invariant (Used <= Text'Last);
            end loop;
            while Used > 0 and then Is_Space_Or_Tab (Text (Used)) loop
               pragma Loop_Invariant (Used <= Text'Last);
               pragma Loop_Variant (Decreases => Used);
               Used := Used - 1;
            end loop;
            while I <= Used loop
               pragma Loop_Invariant (Used <= Text'Last);
               pragma Loop_Variant (Increases => I);
               Link_Syntax.Read_Definition (Text, I, Used, Def, Ok);
               if not Ok then
                  return False;
               end if;
               I := Def.Next;
            end loop;
            return Used > 0;
         end Read_All;

      begin
         --  The usual case, quickly: a definition starts with '['.
         if N.First_Line not in D.Lines'Range or else N.First_Line > N.Last_Line then
            return False;
         end if;
         declare
            F : Positive := D.Lines (N.First_Line).First;
         begin
            while F <= D.Lines (N.First_Line).Last and then Is_Space_Or_Tab (Source (F)) loop
               pragma Loop_Invariant (F >= D.Lines (N.First_Line).First);
               pragma Loop_Variant (Increases => F);
               F := F + 1;
            end loop;
            if F > D.Lines (N.First_Line).Last or else Source (F) /= '[' then
               return False;
            end if;
         end;
         if N.Last_Line not in D.Lines'Range or else D.Lines (N.Last_Line).Last < D.Lines (N.First_Line).First then
            return False;
         end if;
         return Read_All (D.Lines (N.Last_Line).Last - D.Lines (N.First_Line).First + 1);
      end Only_Definitions;

      procedure Setext_Heading_Start (Container : Node_Id; Result : out Start)
      with Pre  => Sound and then Line_No >= 1 and then Container in 1 .. D.Count,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         I  : Positive := Next_Nonspace;
         Ch : constant Character := Peek (Next_Nonspace);
      begin
         Result := None;
         if Indented or else D.Nodes (Container).Kind /= Paragraph or else Ch not in '=' | '-' then
            return;
         end if;
         while Peek (I) = Ch and then I < Positive'Last loop
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
         while Is_Space_Or_Tab (Peek (I)) and then I < Positive'Last loop
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
         if Peek (I) /= ASCII.NUL then
            return;
         end if;
         --  The link reference definitions at the paragraph's start do not
         --  count: if they are all it holds, this line is not an underline,
         --  nor any other block's start: it is the paragraph's text (spec
         --  example 216, and as cmark reads "---" there too).
         if Only_Definitions (D.Nodes (Container)) then
            Close_Unmatched;
            Advance_Next_Nonspace;
            Result := Opened_Leaf;
            return;
         end if;
         Close_Unmatched;
         D.Nodes (Container).Kind := Heading;
         D.Nodes (Container).Setext := True;
         D.Nodes (Container).Level := (if Ch = '=' then 1 else 2);
         Offset := Line_Last + 1;
         Partial_Tab := False;
         Result := Opened_Leaf;
      end Setext_Heading_Start;

      function Is_Thematic_Break return Boolean is
         Ch    : constant Character := Peek (Next_Nonspace);
         Count : Natural := 0;
      begin
         if Indented or else Ch not in '*' | '_' | '-' then
            return False;
         end if;
         for I in Next_Nonspace .. Line_Last loop
            if I in Source'Range then
               if Source (I) = Ch then
                  Count := Count + (if Count < 3 then 1 else 0);   --  three are enough
               elsif not Is_Space_Or_Tab (Source (I)) then
                  return False;
               end if;
            end if;
         end loop;
         return Count >= 3;
      end Is_Thematic_Break;

      procedure Thematic_Break_Start (Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         Child : Node_Id;
      begin
         Result := None;
         if Is_Thematic_Break then
            Close_Unmatched;
            Add_Child (Thematic_Break, Child);
            Offset := Line_Last + 1;
            Partial_Tab := False;
            Result := Opened_Leaf;
         end if;
      end Thematic_Break_Start;

      procedure List_Item_Start (Container : Node_Id; Result : out Start)
      with Pre  => Sound and then Line_No >= 1 and then Container in 1 .. D.Count,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         I         : Positive := Next_Nonspace;
         Ch        : constant Character := Peek (Next_Nonspace);
         Ordered   : Boolean := False;
         Bullet    : Character := Ch;
         Number    : Natural := 0;
         Length    : Natural;
         Padding   : Natural;
         In_Para   : constant Boolean := D.Nodes (Container).Kind = Paragraph;
         Child     : Node_Id;
         Marker_Ix : constant Natural := Indent;
      begin
         Result := None;
         if Indented and then D.Nodes (Container).Kind /= List then
            return;
         end if;
         if Indent >= Code_Indent then
            return;
         end if;
         if Ch in '*' | '+' | '-' then
            Length := 1;
            I := I + 1;
         elsif Is_ASCII_Digit (Ch) then
            declare
               Digit_Count : Natural := 0;
            begin
               while Is_ASCII_Digit (Peek (I)) and then Digit_Count < 10 and then I < Positive'Last loop
                  pragma Loop_Invariant (Number < 10 ** Natural'Min (Digit_Count, 9));
                  pragma Loop_Variant (Increases => I);
                  --  A tenth digit makes no marker: it is not counted in.
                  if Digit_Count < 9 then
                     Number := Number * 10 + (Character'Pos (Peek (I)) - Character'Pos ('0'));
                  end if;
                  Digit_Count := Digit_Count + 1;
                  I := I + 1;
               end loop;
               if Digit_Count > 9 or else Peek (I) not in '.' | ')' or else (In_Para and then Number /= 1) then
                  return;
               end if;
               Ordered := True;
               Bullet := Peek (I);
               Length := Digit_Count + 1;
               I := I + 1;
            end;
         else
            return;
         end if;
         --  The marker is followed by a space, a tab or the line's end.
         if not (Peek (I) = ASCII.NUL or else Is_Space_Or_Tab (Peek (I))) then
            return;
         end if;
         --  An empty item cannot interrupt a paragraph.
         if In_Para then
            declare
               J : Positive := I;
            begin
               while Is_Space_Or_Tab (Peek (J)) and then J < Positive'Last loop
                  pragma Loop_Variant (Increases => J);
                  J := J + 1;
               end loop;
               if Peek (J) = ASCII.NUL then
                  return;
               end if;
            end;
         end if;
         Advance_Next_Nonspace;
         Advance_Offset (Length, True);
         declare
            Start_Column : constant Natural := Column;
            Start_Offset : constant Positive := Offset;
            Start_Tab    : constant Boolean := Partial_Tab;
         begin
            --  Each step forwards at least a column while there is space to
            --  take, so five steps always reach five columns.
            for Step in 1 .. 5 loop
               pragma Loop_Invariant (Sound and then Column >= Start_Column and then D.Count = D.Count'Loop_Entry);
               Advance_Offset (1, True);
               exit when not (Column - Start_Column < 5 and then Is_Space_Or_Tab (Peek (Offset)));
            end loop;
            declare
               Blank_Item : constant Boolean := Peek (Offset) = ASCII.NUL;
               After      : constant Natural := Column - Start_Column;
            begin
               if After >= 5 or else After < 1 or else Blank_Item then
                  Padding := Length + 1;
                  Column := Start_Column;
                  Offset := Start_Offset;
                  Partial_Tab := Start_Tab;
                  if Is_Space_Or_Tab (Peek (Offset)) then
                     Advance_Offset (1, True);
                  end if;
               else
                  Padding := Length + After;
               end if;
            end;
         end;
         Close_Unmatched;
         --  A new list unless the tip is a list of the same kind of marker.
         if not (Tip_Is (List) and then D.Nodes (Tip).Ordered = Ordered and then D.Nodes (Tip).Bullet = Bullet) then
            Add_Child (List, Child);
            if Stopped then
               return;
            end if;
            D.Nodes (Child).Ordered := Ordered;
            D.Nodes (Child).Bullet := Bullet;
            D.Nodes (Child).Start := Number;
         end if;
         Add_Child (Item, Child);
         if Stopped then
            return;
         end if;
         D.Nodes (Child).Ordered := Ordered;
         D.Nodes (Child).Bullet := Bullet;
         D.Nodes (Child).Marker_Offset := Marker_Ix;
         D.Nodes (Child).Padding := Padding;
         Result := Opened_Container;
      end List_Item_Start;

      procedure Indented_Code_Start (Result : out Start)
      with Pre  => Sound and then Line_No >= 1,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         Child : Node_Id;
      begin
         Result := None;
         if Indented and then not Tip_Is (Paragraph) and then not Blank then
            Advance_Offset (Code_Indent, True);
            Close_Unmatched;
            Add_Child (Code_Block, Child);
            Result := Opened_Leaf;
         end if;
      end Indented_Code_Start;

      --  A delimiter row under a paragraph whose last line is a row of as
      --  many cells: that line and this one begin a table (GFM's tables,
      --  as cmark-gfm reads them). The paragraph's other lines stay a
      --  paragraph. It is tried last, as cmark-gfm tries its extensions.
      procedure Table_Start (Container : Node_Id; Result : out Start)
      with Pre  => Sound and then Line_No >= 1 and then Container in 1 .. D.Count,
           Post => Sound and then D.Count >= D.Count'Old and then (if Stopped'Old then Stopped)
                   and then (if Result = Opened_Container and then not Stopped then D.Count > D.Count'Old)
      is
         P       : constant Node := D.Nodes (Container);
         Header  : Line;
         Columns : Natural;
         Child   : Node_Id;
      begin
         Result := None;
         if not Tables or else Indented or else Blank or else P.Kind /= Paragraph or else Container /= Tip
           or else P.Table_Tried or else P.Last_Line < P.First_Line or else P.Last_Line /= D.Used
           or else P.Last_Line not in D.Lines'Range or else Line_No < 2
           or else Next_Nonspace not in Source'Range or else Next_Nonspace > Line_Last
           or else not Pipe_Tables.Is_Delimiter_Row (Source, Next_Nonspace, Line_Last)
         then
            return;
         end if;
         Header := D.Lines (P.Last_Line);
         Columns := (if Header.First in Source'Range and then Header.Last >= Header.First
                     then Pipe_Tables.Cell_Count (Source, Header.First, Header.Last) else 0);
         if Columns = 0 or else Columns /= Pipe_Tables.Cell_Count (Source, Next_Nonspace, Line_Last) then
            D.Nodes (Container).Table_Tried := True;
            return;
         end if;
         Close_Unmatched;
         if P.First_Line = P.Last_Line then
            --  The paragraph was the header row alone: it becomes the table.
            D.Nodes (Container).Kind := Pipe_Table;
            D.Nodes (Container).Columns := Columns;
         else
            D.Nodes (Container).Last_Line := P.Last_Line - 1;
            Finalize (Container, Line_No - 2);
            Add_Child (Pipe_Table, Child);
            if Stopped or else Child not in 1 .. D.Count then
               return;
            end if;
            D.Nodes (Child).First_Line := P.Last_Line;
            D.Nodes (Child).Last_Line := P.Last_Line;
            D.Nodes (Child).Start_Line := Line_No - 1;
            D.Nodes (Child).Columns := Columns;
         end if;
         Advance_Next_Nonspace;
         Opened_Table := True;
         Result := Opened_Leaf;
      end Table_Start;

      -------------------------------------------------- one line

      procedure Incorporate_Line
      with Pre  => Sound and then Line_No >= 1 and then not Partial_Tab,
           Post => Sound
      is
         Container    : Node_Id := 1;
         Matched_Leaf : Boolean;
      begin
         Old_Tip := Tip;
         Opened_Table := False;
         Offset := Line_First;
         Column := 0;
         Blank := False;
         Partial_Tab := False;

         --  Continue the open blocks, from the document down.
         loop
            pragma Loop_Invariant (Sound and then Container in 1 .. D.Count);
            pragma Loop_Variant (Increases => Container);
            declare
               Last : constant Node_Id := D.Nodes (Container).Last_Child;
               Res  : Continuation;
            begin
               exit when Last = No_Node or else not D.Nodes (Last).Open;
               Container := Last;
               Find_Next_Nonspace;
               Continue (Container, Res);
               case Res is
                  when Matched =>
                     null;
                  when Failed =>
                     Container := D.Nodes (Container).Parent;
                     exit;
                  when Consumed =>
                     return;   --  a closing fence: the line is done
               end case;
            end;
         end loop;

         All_Closed := Container = Old_Tip;
         Last_Matched := Container;
         --  A paragraph's or a table's line may begin another block.
         Matched_Leaf := D.Nodes (Container).Kind not in Paragraph | Pipe_Table
                         and then Accepts_Lines (D.Nodes (Container).Kind);

         --  Open new blocks.
         while not Matched_Leaf and then not Stopped and then Container /= No_Node loop
            pragma Loop_Invariant (Sound and then Container in 1 .. D.Count);
            pragma Loop_Variant (Increases => D.Count);
            Find_Next_Nonspace;
            declare
               R : Start := None;
            begin
               Block_Quote_Start (R);
               if R = None then
                  ATX_Heading_Start (R);
               end if;
               if R = None then
                  Fenced_Code_Start (R);
               end if;
               if R = None then
                  HTML_Block_Start (D.Nodes (Container).Kind, R);
               end if;
               if R = None then
                  Setext_Heading_Start (Container, R);
               end if;
               if R = None then
                  Thematic_Break_Start (R);
               end if;
               if R = None then
                  List_Item_Start (Container, R);
               end if;
               if R = None then
                  Indented_Code_Start (R);
               end if;
               if R = None then
                  Table_Start (Container, R);
               end if;
               case R is
                  when None =>
                     Advance_Next_Nonspace;
                     exit;
                  when Opened_Container =>
                     Container := Tip;
                  when Opened_Leaf =>
                     Container := Tip;
                     Matched_Leaf := True;
               end case;
            end;
         end loop;
         if Stopped or else Container not in 1 .. D.Count then
            return;
         end if;

         --  A blank line marks the container (and its last child), unless
         --  it cannot count: a quote's line starts with '>', a heading or
         --  break holds one line, blanks in fenced code do not part a list,
         --  nor does an item's own first, empty, line. Its ancestors are
         --  marked not blank.
         declare
            C : constant Node := D.Nodes (Container);
         begin
            if Blank and then C.Last_Child /= No_Node then
               D.Nodes (C.Last_Child).Last_Line_Blank := True;
            end if;
            D.Nodes (Container).Last_Line_Blank := Blank
              and then C.Kind not in Block_Quote | Heading | Thematic_Break
              and then not (C.Kind = Code_Block and then C.Fenced)
              and then not (C.Kind = Item and then C.First_Child = No_Node and then C.Start_Line = Line_No);
            --  A table of a header alone ends as if a blank line followed
            --  (in cmark-gfm the rest of its delimiter row reads as one), so
            --  a list it is in, followed by more, is loose.
            if Opened_Table then
               D.Nodes (Container).Last_Line_Blank := True;
            end if;
         end;
         declare
            Up : Node_Id := D.Nodes (Container).Parent;
         begin
            for Step in 1 .. D.Count loop
               exit when Up not in D.Nodes'Range;
               D.Nodes (Up).Last_Line_Blank := False;
               Up := D.Nodes (Up).Parent;
            end loop;
         end;

         --  What is left of the line is text.
         if not All_Closed and then not Blank and then Tip_Is (Paragraph) then
            Add_Line (To => Line_Last);   --  a lazy continuation line
         else
            Close_Unmatched;
            declare
               K : constant Block_Kind := D.Nodes (Container).Kind;
            begin
               if K = Pipe_Table and then Offset in Source'Range and then Offset <= Line_Last
                 and then not Opened_Table
               then
                  --  A body row: the cells it lacks are counted.
                  declare
                     Has  : constant Natural := Pipe_Tables.Cell_Count (Source, Offset, Line_Last);
                     Want : constant Natural := D.Nodes (Container).Columns;
                  begin
                     if Has < Want and then D.Nodes (Container).Filled <= Max_Filled_Cells
                       and then Want - Has <= Natural'Last - D.Nodes (Container).Filled
                     then
                        D.Nodes (Container).Filled := D.Nodes (Container).Filled + (Want - Has);
                     end if;
                  end;
               end if;
               if Accepts_Lines (K) then
                  Add_Line (To => Line_Last);
                  if K = HTML_Block and then D.Nodes (Container).HTML_Kind in 1 .. 5
                    and then Offset <= Line_Last
                    and then Tags.Block_Ends (Source, Offset, Line_Last, D.Nodes (Container).HTML_Kind)
                  then
                     Finalize (Container, Line_No);
                  end if;
               elsif Offset <= Line_Last and then not Blank then
                  --  An item's task marker, before its first paragraph.
                  if K = Item and then D.Nodes (Container).First_Child = No_Node
                    and then D.Nodes (Container).Task_At = 0
                    and then Next_Nonspace in Line_First .. Line_Last
                    and then Line_Last - Next_Nonspace >= 3
                    and then Source (Next_Nonspace) = '['
                    and then Source (Next_Nonspace + 1) in ' ' | 'x' | 'X'
                    and then Source (Next_Nonspace + 2) = ']'
                    and then Source (Next_Nonspace + 3) in ' ' | ASCII.HT | ASCII.VT | ASCII.FF
                  then
                     D.Nodes (Container).Task_At := Next_Nonspace;
                     Advance_Next_Nonspace;
                     Advance_Offset (3, False);
                     Find_Next_Nonspace;
                  end if;
                  if not Blank then
                     declare
                        Child : Node_Id;
                     begin
                        Add_Child (Paragraph, Child);
                        if not Stopped then
                           Advance_Next_Nonspace;
                           Add_Line (To => Line_Last);
                        end if;
                     end;
                  end if;
               end if;
            end;
         end if;
      end Incorporate_Line;

      I : Positive;
   begin
      D.Count := 1;
      D.Used := 0;
      D.Result := Parsed;
      D.Nodes (1) := (Kind => Root, Start_Line => 1, End_Line => 0, others => <>);
      if Source'Length > Max_Source or else Source'Last > Positive'Last - Max_Source then
         D.Result := Too_Long;
         D.Nodes (1).Open := False;
         return;
      end if;
      if Source'Length = 0 then
         D.Nodes (1).Open := False;   --  nothing to read; its bounds may be any
         return;
      end if;
      I := Source'First;
      Line_First := Source'First;
      Line_Last := Source'First - 1;
      Offset := Source'First;
      Next_Nonspace := Source'First;
      while I <= Source'Last and then not Stopped loop
         pragma Loop_Invariant (Sound and then I >= Source'First and then Line_No <= I - Source'First);
         pragma Loop_Variant (Increases => I);
         --  One line: to LF, CR or CR LF.
         declare
            J : Positive := I;
         begin
            while J <= Source'Last and then Source (J) /= ASCII.LF and then Source (J) /= ASCII.CR loop
               pragma Loop_Invariant (J in I .. Source'Last);
               pragma Loop_Variant (Increases => J);
               J := J + 1;
            end loop;
            Line_First := I;
            Line_Last := J - 1;
            Partial_Tab := False;
            Line_No := Line_No + 1;
            Incorporate_Line;
            if J <= Source'Last and then Source (J) = ASCII.CR and then J < Source'Last
              and then Source (J + 1) = ASCII.LF
            then
               J := J + 1;
            end if;
            I := J + 1;
         end;
      end loop;
      --  Close everything still open.
      while Tip /= No_Node loop
         pragma Loop_Invariant (Sound);
         pragma Loop_Variant (Decreases => Tip);
         Finalize (Tip, Line_No);
      end loop;
   end Parse;

end Libellus.Blocks;
