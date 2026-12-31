with Libellus.Case_Fold_Table;
with Libellus.Classes;  use Libellus.Classes;
with Libellus.Entities;
with Libellus.Link_Syntax; use Libellus.Link_Syntax;
with Libellus.Pipe_Tables;
with Libellus.Tags;
with Libellus.UTF8;

package body Libellus.Inlines with SPARK_Mode is

   use Blocks;

   --  A character reference at S (I) ('&'): its code points and length,
   --  or Length 0 when there is none.
   procedure Reference_At (S : String; I : Positive; One, Two : out Code_Point; Length : out Natural)
   with Pre  => I in S'Range and then S'Last < Positive'Last - 1,
        Post => Length <= S'Last - I + 1;

   procedure Reference_At (S : String; I : Positive; One, Two : out Code_Point; Length : out Natural) is
      J : Positive := I + 1;
   begin
      One := 0;
      Two := 0;
      Length := 0;
      if J <= S'Last and then S (J) = '#' then
         J := J + 1;
         declare
            Hex         : constant Boolean := J <= S'Last and then S (J) in 'x' | 'X';
            Value       : Natural := 0;
            Digits_Read : Natural := 0;
            Limit       : constant Natural := (if Hex then 6 else 7);
         begin
            if Hex then
               J := J + 1;
            end if;
            while J <= S'Last and then Digits_Read < Limit loop
               pragma Loop_Invariant (J in I + 2 .. S'Last and then Value <= 16#11_0000# * 16 + 15);
               pragma Loop_Variant (Increases => J);
               declare
                  Ch : constant Character := S (J);
                  V  : Integer := -1;
               begin
                  if Ch in '0' .. '9' then
                     V := Character'Pos (Ch) - Character'Pos ('0');
                  elsif Hex and then Ch in 'a' .. 'f' then
                     V := Character'Pos (Ch) - Character'Pos ('a') + 10;
                  elsif Hex and then Ch in 'A' .. 'F' then
                     V := Character'Pos (Ch) - Character'Pos ('A') + 10;
                  end if;
                  exit when V < 0;
                  --  Past U+10FFFF it is wrong whatever follows: it stays past.
                  Value := Natural'Min (Value, 16#11_0000#) * (if Hex then 16 else 10) + V;
                  Digits_Read := Digits_Read + 1;
                  J := J + 1;
               end;
            end loop;
            if Digits_Read > 0 and then J <= S'Last and then S (J) = ';' then
               One := (if Value = 0 or else Value > 16#10_FFFF# or else Value in 16#D800# .. 16#DFFF#
                       then Replacement else Code_Point (Value));
               Length := J - I + 1;
            end if;
         end;
      else
         while J <= S'Last and then J - I <= Entities.Longest_Name and then Is_ASCII_Alphanumeric (S (J)) loop
            pragma Loop_Invariant (J in I + 1 .. S'Last);
            pragma Loop_Variant (Increases => J);
            J := J + 1;
         end loop;
         if J > I + 1 and then J <= S'Last and then S (J) = ';' then
            declare
               Found : Boolean;
            begin
               Entities.Lookup (S (I + 1 .. J - 1), One, Two, Found);
               if Found then
                  Length := J - I + 1;
               end if;
            end;
         end if;
      end if;
   end Reference_At;

   procedure Unescape (S : String; Into : in out String; Last : out Natural) is
      I : Positive := Positive'Max (1, S'First);   --  S'First may be 0 when S is empty

      procedure Put (P : Code_Point)
      with Pre => Into'First = 1 and then Last <= Into'Last, Post => Last <= Into'Last
      is
         N : constant Positive := UTF8.Encoded_Length (P);
      begin
         if N <= Into'Last - Last then
            UTF8.Encode (P, Into, Last + 1);
            Last := Last + N;
         end if;
      end Put;

      procedure Put_Char (Ch : Character)
      with Pre => Into'First = 1 and then Last <= Into'Last, Post => Last <= Into'Last
      is
      begin
         if Last < Into'Last then
            Last := Last + 1;
            Into (Last) := Ch;
         end if;
      end Put_Char;
   begin
      Last := 0;
      while I <= S'Last loop
         pragma Loop_Invariant (I >= S'First and then I >= 1 and then Last <= Into'Last);
         pragma Loop_Variant (Increases => I);
         if S (I) = '\' and then I < S'Last and then Is_ASCII_Punctuation (S (I + 1)) then
            Put_Char (S (I + 1));
            I := I + 2;
         elsif S (I) = '&' then
            declare
               One, Two : Code_Point;
               Length   : Natural;
            begin
               Reference_At (S, I, One, Two, Length);
               if Length > 0 then
                  Put (One);
                  if Two /= 0 then
                     Put (Two);
                  end if;
                  I := I + Length;
               else
                  Put_Char ('&');
                  I := I + 1;
               end if;
            end;
         else
            Put_Char (S (I));
            I := I + 1;
         end if;
      end loop;
   end Unescape;

   procedure Read (Source : String; D : Blocks.Document; C : in out Content) is

      Full : Boolean := False;   --  out of room: stop

      --  What the reading keeps true (for the proof): every link between
      --  inlines names one that exists, and every definition's label lies
      --  in the labels written.
      function Linked (K : Inline_Id) return Boolean is
        (C.Nodes (K).Parent <= C.Count and then C.Nodes (K).First_Child <= C.Count
         and then C.Nodes (K).Last_Child <= C.Count and then C.Nodes (K).Next <= C.Count
         and then C.Nodes (K).Prev <= C.Count)
      with Ghost, Pre => C.Count <= C.Max_Inlines and then K in 1 .. C.Count;

      function Sound return Boolean is
        (C.Count <= C.Max_Inlines and then C.Max_Inlines < Inline_Id'Last
         and then C.Text_Used <= C.Max_Text and then C.Max_Text <= Blocks.Max_Source + 16
         and then C.Labels_Used <= C.Max_Labels and then C.Max_Labels < Natural'Last
         and then C.Ref_Count <= C.Max_Refs
         and then (for all R in 1 .. C.Ref_Count => C.Refs (R).Label_Last <= C.Labels_Used)
         and then (for all K in 1 .. C.Count => Linked (K)))
      with Ghost;

      ---------------------------------------------------------- the tree

      --  The tree's few changes, each with what it keeps (for the proof).
      procedure New_Node (Kind : Inline_Kind; First : Positive; Last : Natural; N : out Inline_Id)
      with Pre  => Sound,
           Post => Sound and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
                   and then (if N = No_Inline then Full and then C.Count = C.Count'Old
                             else N = C.Count and then C.Count = C.Count'Old + 1
                                  and then C.Nodes (N).Kind = Kind)
      is
      begin
         if C.Count >= C.Max_Inlines then
            Full := True;
            C.Result := Out_Of_Room;
            N := No_Inline;
            return;
         end if;
         C.Count := C.Count + 1;
         N := C.Count;
         C.Nodes (N) := (Kind => Kind, First => First, Last => Last, others => <>);
      end New_Node;

      procedure Append_Child (Parent, N : Inline_Id)
      with Pre  => Sound and then Parent in 1 .. C.Count and then N in 1 .. C.Count,
           Post => Sound and then C.Count = C.Count'Old
                   and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
      is
         L : constant Inline_Id := C.Nodes (Parent).Last_Child;
      begin
         C.Nodes (N).Parent := Parent;
         C.Nodes (N).Prev := L;
         C.Nodes (N).Next := No_Inline;
         if L = No_Inline then
            C.Nodes (Parent).First_Child := N;
         else
            C.Nodes (L).Next := N;
         end if;
         C.Nodes (Parent).Last_Child := N;
      end Append_Child;

      procedure Unlink (N : Inline_Id)
      with Pre  => Sound and then N in 1 .. C.Count,
           Post => Sound and then C.Count = C.Count'Old
                   and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
      is
         P : constant Inline_Id := C.Nodes (N).Parent;
         A : constant Inline_Id := C.Nodes (N).Prev;
         B : constant Inline_Id := C.Nodes (N).Next;
      begin
         if A = No_Inline then
            if P /= No_Inline then
               C.Nodes (P).First_Child := B;
            end if;
         else
            C.Nodes (A).Next := B;
         end if;
         if B = No_Inline then
            if P /= No_Inline then
               C.Nodes (P).Last_Child := A;
            end if;
         else
            C.Nodes (B).Prev := A;
         end if;
         C.Nodes (N).Parent := No_Inline;
         C.Nodes (N).Prev := No_Inline;
         C.Nodes (N).Next := No_Inline;
      end Unlink;

      procedure Insert_After (Ref, N : Inline_Id)
      with Pre  => Sound and then Ref in 1 .. C.Count and then N in 1 .. C.Count,
           Post => Sound and then C.Count = C.Count'Old
                   and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
      is
         P : constant Inline_Id := C.Nodes (Ref).Parent;
         B : constant Inline_Id := C.Nodes (Ref).Next;
      begin
         C.Nodes (N).Parent := P;
         C.Nodes (N).Prev := Ref;
         C.Nodes (N).Next := B;
         C.Nodes (Ref).Next := N;
         if B /= No_Inline then
            C.Nodes (B).Prev := N;
         elsif P /= No_Inline then
            C.Nodes (P).Last_Child := N;
         end if;
      end Insert_After;

      --  The siblings after From and before Upto (No_Inline: to the end)
      --  become the children of N, which takes their place after From.
      procedure Wrap (From, Upto, N : Inline_Id)
      with Pre  => Sound and then From in 1 .. C.Count and then N in 1 .. C.Count and then Upto <= C.Count,
           Post => Sound and then C.Count = C.Count'Old
                   and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
      is
         Cur : Inline_Id := C.Nodes (From).Next;
      begin
         --  A walk along siblings, which are fewer than the inlines.
         for Step in 1 .. C.Count loop
            pragma Loop_Invariant (Sound and then Cur <= C.Count and then C.Count = C.Count'Loop_Entry
                                   and then C.Delims = C.Delims'Loop_Entry
                                   and then C.Brackets = C.Brackets'Loop_Entry);
            exit when Cur = No_Inline or else Cur = Upto;
            declare
               Following : constant Inline_Id := C.Nodes (Cur).Next;
            begin
               Unlink (Cur);
               Append_Child (N, Cur);
               Cur := Following;
            end;
         end loop;
         Insert_After (From, N);
      end Wrap;

      --  Where link or picture L leads, as read.
      procedure Set_Link (L : Inline_Id; DF : Positive; DL : Natural; Titled : Boolean; TF : Positive; TL : Natural)
      with Pre  => Sound and then L in 1 .. C.Count,
           Post => Sound and then C.Count = C.Count'Old
                   and then C.Delims = C.Delims'Old and then C.Brackets = C.Brackets'Old
      is
      begin
         C.Nodes (L).Dest_First := DF;
         C.Nodes (L).Dest_Last := DL;
         C.Nodes (L).Has_Title := Titled;
         C.Nodes (L).Title_First := TF;
         C.Nodes (L).Title_Last := TL;
      end Set_Link;

      ---------------------------------------------------------- characters

      function Is_Escapable (Ch : Character) return Boolean renames Is_ASCII_Punctuation;

      --  The code point before Text (I), or LF (whitespace) at the start.
      function Before (I, First : Positive) return Code_Point
      with Pre => C.Max_Text <= Blocks.Max_Source + 16 and then I <= C.Max_Text + 1
      is
         K : Positive;
         P : Code_Point;
         N : Positive;
      begin
         if I <= First then
            return 10;
         end if;
         K := UTF8.Previous_Start (C.Text (First .. I - 1), I);
         pragma Assert (K in C.Text'Range);
         UTF8.Decode (C.Text, K, P, N);
         return P;
      end Before;

      function After (I : Positive; Last : Natural) return Code_Point
      with Pre => Last <= C.Max_Text
      is
         P : Code_Point;
         N : Positive;
      begin
         if I > Last then
            return 10;
         end if;
         UTF8.Decode (C.Text (I .. Last), I, P, N);
         return P;
      end After;

      function Is_Space_Point (P : Code_Point) return Boolean is (Is_Unicode_Whitespace (P));
      function Is_Punct_Point (P : Code_Point) return Boolean is (Is_Unicode_Punctuation (P));

      ---------------------------------------------------------- labels

      --  The case folding of P, by binary search; P itself when it has none.
      procedure Fold (P : Code_Point; One, Two, Three : out Code_Point) is
         use Case_Fold_Table;
         Lo : Natural := Table'First;
         Hi : Natural := Table'Last;
      begin
         One := P;
         Two := 0;
         Three := 0;
         while Lo <= Hi loop
            pragma Loop_Invariant (Lo >= Table'First and then Hi <= Table'Last);
            pragma Loop_Variant (Decreases => Hi - Lo);
            declare
               Mid : constant Positive := Lo + (Hi - Lo) / 2;
            begin
               if Table (Mid).From = P then
                  One := Table (Mid).One;
                  Two := Table (Mid).Two;
                  Three := Table (Mid).Three;
                  return;
               elsif Table (Mid).From < P then
                  Lo := Mid + 1;
               else
                  exit when Mid = Table'First;
                  Hi := Mid - 1;
               end if;
            end;
         end loop;
      end Fold;

      --  Text (First .. Last), a label without its brackets, normalised
      --  into Labels: case folded, its ends trimmed, each run of spaces,
      --  tabs and line feeds one space. LF, LL: where it went.
      procedure Normalize (First : Positive; Last : Natural; LF_Out, LL : out Natural)
      with Pre  => Sound and then Last <= C.Max_Text,
           Post => Sound and then C.Count = C.Count'Old and then C.Ref_Count = C.Ref_Count'Old
                   and then C.Refs = C.Refs'Old
                   and then C.Labels_Used >= C.Labels_Used'Old and then LF_Out = C.Labels_Used'Old + 1
                   and then LL = C.Labels_Used
                   and then C.Nodes = C.Nodes'Old and then C.Delims = C.Delims'Old
                   and then C.Brackets = C.Brackets'Old
      is
         I       : Positive := First;
         Pending : Boolean := False;   --  a space to write before the next character
         Start   : constant Positive := C.Labels_Used + 1;

         procedure Put (P : Code_Point)
         with Pre  => Sound,
              Post => Sound and then C.Labels_Used >= C.Labels_Used'Old and then C.Count = C.Count'Old
                      and then C.Ref_Count = C.Ref_Count'Old and then C.Refs = C.Refs'Old
                      and then C.Nodes = C.Nodes'Old and then C.Delims = C.Delims'Old
                      and then C.Brackets = C.Brackets'Old
         is
            N : constant Positive := UTF8.Encoded_Length (P);
         begin
            if N > C.Labels'Last - C.Labels_Used then
               Full := True;
               C.Result := Out_Of_Room;
               return;
            end if;
            UTF8.Encode (P, C.Labels, C.Labels_Used + 1);
            C.Labels_Used := C.Labels_Used + N;
         end Put;
      begin
         while I <= Last loop
            pragma Loop_Invariant (Sound and then I >= First and then C.Labels_Used >= Start - 1
                                   and then C.Count = C.Count'Loop_Entry and then C.Ref_Count = C.Ref_Count'Loop_Entry
                                   and then C.Refs = C.Refs'Loop_Entry
                                   and then C.Nodes = C.Nodes'Loop_Entry and then C.Delims = C.Delims'Loop_Entry
                                   and then C.Brackets = C.Brackets'Loop_Entry);
            pragma Loop_Variant (Increases => I);
            declare
               P             : Code_Point;
               N             : Positive;
               A, B, Third   : Code_Point;
            begin
               UTF8.Decode (C.Text (I .. Last), I, P, N);
               if P in 32 | 9 | 10 | 13 then
                  Pending := C.Labels_Used >= Start;
               else
                  if Pending then
                     Put (32);
                     Pending := False;
                  end if;
                  Fold (P, A, B, Third);
                  Put (A);
                  if B /= 0 then
                     Put (B);
                  end if;
                  if Third /= 0 then
                     Put (Third);
                  end if;
               end if;
               I := I + N;
            end;
         end loop;
         LF_Out := Start;
         LL := C.Labels_Used;
      end Normalize;

      --  The definition whose label matches Text (First .. Last), or 0.
      procedure Find_Reference (First : Positive; Last : Natural; Found : out Natural)
      with Pre  => Sound and then Last <= C.Max_Text,
           Post => Sound and then Found <= C.Ref_Count and then C.Count = C.Count'Old
                   and then C.Ref_Count = C.Ref_Count'Old and then C.Labels_Used = C.Labels_Used'Old
                   and then C.Nodes = C.Nodes'Old and then C.Delims = C.Delims'Old
                   and then C.Brackets = C.Brackets'Old
      is
         Mark          : constant Natural := C.Labels_Used;
         LFirst, LLast : Natural;
      begin
         Found := 0;
         Normalize (First, Last, LFirst, LLast);
         if LLast >= LFirst then
            for R in 1 .. C.Ref_Count loop
               if C.Labels (C.Refs (R).Label_First .. C.Refs (R).Label_Last) = C.Labels (LFirst .. LLast) then
                  Found := R;
                  exit;
               end if;
            end loop;
         end if;
         C.Labels_Used := Mark;   --  the label was only for comparing
      end Find_Reference;


      ---------------------------------------------------------- definitions

      --  Link reference definitions at the start of Text (First .. Last):
      --  each is recorded (the first of a label wins) and First moves past.
      procedure Definitions (First : in out Positive; Last : Natural)
      with Pre  => Sound and then Last <= C.Max_Text and then First <= Last + 1,
           Post => Sound and then First <= Last + 1 and then C.Count = C.Count'Old
      is
         Def   : Link_Syntax.Definition;
         Ok    : Boolean;
         Taken : Natural;
      begin
         while First <= Last and then not Full loop
            pragma Loop_Invariant (Sound and then First <= Last + 1 and then C.Count = C.Count'Loop_Entry);
            pragma Loop_Variant (Increases => First);
            Link_Syntax.Read_Definition (C.Text, First, Last, Def, Ok);
            exit when not Ok;
            Find_Reference (Def.Label_First, Def.Label_Last, Taken);
            if Taken = 0 then
               if C.Ref_Count >= C.Refs'Last then
                  Full := True;
                  C.Result := Out_Of_Room;
                  return;
               end if;
               declare
                  R : Reference;
               begin
                  Normalize (Def.Label_First, Def.Label_Last, R.Label_First, R.Label_Last);
                  C.Ref_Count := C.Ref_Count + 1;
                  R.Dest_First := Def.Dest_First;
                  R.Dest_Last := Def.Dest_Last;
                  R.Has_Title := Def.Has_Title;
                  R.Title_First := Def.Title_First;
                  R.Title_Last := Def.Title_Last;
                  C.Refs (C.Ref_Count) := R;
               end;
            end if;
            First := Def.Next;
         end loop;
      end Definitions;

      ---------------------------------------------------------- one block

      procedure Parse (Root : Inline_Id; First : Positive; Last : Natural)
      with Pre  => Sound and then Root in 1 .. C.Count and then Last <= C.Max_Text and then First <= Last + 1,
           Post => Sound
      is
         I          : Positive := First;
         Delim_Top  : Natural := 0;     --  the delimiter stack's top, 0 when empty
         Delim_Used : Natural := 0;
         Brack_Top  : Natural := 0;     --  the bracket stack's top (an index; brackets are a plain stack)

         --  What the two stacks keep true (for the proof). A delimiter's
         --  links point down to an earlier one and up to a later one, so
         --  every walk along them ends; each names an inline that exists.
         function Stacked return Boolean is
           (Delim_Used <= C.Max_Stack and then Delim_Top <= Delim_Used and then Brack_Top <= C.Max_Stack
            and then (for all K in 1 .. Delim_Used =>
                        C.Delims (K).Prev < K
                        and then (C.Delims (K).Next = 0
                                  or else (C.Delims (K).Next > K and then C.Delims (K).Next <= Delim_Used))
                        and then C.Delims (K).Node in 1 .. C.Count)
            and then (for all K in 1 .. Brack_Top =>
                        C.Brackets (K).Bottom <= Delim_Used and then C.Brackets (K).Node in 1 .. C.Count))
         with Ghost;

         --  All a step of the parse needs.
         function Ready return Boolean is
           (Sound and then Stacked and then Root in 1 .. C.Count and then Last <= C.Max_Text)
         with Ghost;

         --  An ending of raw HTML that was looked for and not found: from
         --  further on it cannot be found either. Without this, a text full
         --  of "<!--" would be read to its end once for each.
         type Ending is (Comment, Instruction, CDATA, Declaration);
         Missing    : array (Ending) of Boolean := [others => False];

         procedure Add (Kind : Inline_Kind; F : Positive; L : Natural) is
            N : Inline_Id;
         begin
            New_Node (Kind, F, L, N);
            if N /= No_Inline then
               Append_Child (Root, N);
            end if;
         end Add;

         procedure Add_Char (One : Code_Point; Two : Code_Point := 0) is
            N : Inline_Id;
         begin
            New_Node (Char, 1, 0, N);
            if N /= No_Inline then
               C.Nodes (N).One := One;
               C.Nodes (N).Two := Two;
               Append_Child (Root, N);
            end if;
         end Add_Char;

         procedure Remove_Delimiter (K : Positive)
         with Pre  => Ready and then K in 1 .. Delim_Used,
              Post => Ready and then Delim_Used = Delim_Used'Old and then Brack_Top = Brack_Top'Old
                      and then C.Count = C.Count'Old and then C.Nodes = C.Nodes'Old
                      and then C.Brackets = C.Brackets'Old
                      and then (for all X in C.Delims'Range => C.Delims (X).Count = C.Delims'Old (X).Count)
         is
            P : constant Natural := C.Delims (K).Prev;
            N : constant Natural := C.Delims (K).Next;
         begin
            if P /= 0 then
               C.Delims (P).Next := N;
            end if;
            if N /= 0 then
               C.Delims (N).Prev := P;
            else
               Delim_Top := P;
            end if;
         end Remove_Delimiter;

         --  The emphasis among the delimiters above Bottom (the spec's
         --  "process emphasis"); afterwards they are all gone.
         procedure Process_Emphasis (Bottom : Natural)
         with Pre  => Ready and then Bottom <= Delim_Used,
              Post => Ready and then Delim_Used = Delim_Used'Old and then Brack_Top = Brack_Top'Old
                      and then C.Count >= C.Count'Old
         is
            --  For each delimiter character: '_', '*' and GFM's '~'.
            type Run_Char is range 0 .. 2;
            type Bottoms is array (Run_Char, 0 .. 5) of Natural;
            Openers_Bottom : Bottoms := [others => [others => Bottom]];
            Closer         : Natural := 0;
            Count_At_Start : constant Inline_Id := C.Count with Ghost;
         begin
            --  The first delimiter above Bottom.
            Closer := Delim_Top;
            while Closer /= 0 and then C.Delims (Closer).Prev /= Bottom loop
               pragma Loop_Invariant (Closer <= Delim_Used);
               pragma Loop_Variant (Decreases => Closer);
               Closer := C.Delims (Closer).Prev;
            end loop;
            if Delim_Top = Bottom then
               Closer := 0;
            end if;
            while Closer /= 0 loop
               pragma Loop_Invariant (Ready and then Closer <= Delim_Used
                                      and then Delim_Used = Delim_Used'Loop_Entry
                                      and then Brack_Top = Brack_Top'Loop_Entry
                                      and then C.Count >= C.Count'Loop_Entry
                                      and then (for all Which in Run_Char =>
                                                   (for all Slot in 0 .. 5 =>
                                                      Openers_Bottom (Which, Slot) <= Delim_Used)));
               pragma Loop_Variant (Increases => Closer, Decreases => C.Delims (Closer).Count);
               --  A spent delimiter (none is left on the stack; for the
               --  proof, which needs the closer's count to fall) closes nothing.
               if not C.Delims (Closer).Can_Close or else C.Delims (Closer).Count = 0 then
                  Closer := C.Delims (Closer).Next;
               else
                  declare
                     Cl      : constant Delimiter := C.Delims (Closer);
                     Tilde   : constant Boolean := Cl.Ch = '~';
                     --  cmark-gfm keeps one bottom for each length of a tilde run.
                     Slot    : constant Natural :=
                       (if Tilde then Cl.Initial mod 3 else (if Cl.Can_Open then 3 else 0) + Cl.Initial mod 3);
                     Which   : constant Run_Char := (if Tilde then 2 elsif Cl.Ch = '*' then 1 else 0);
                     Opener  : Natural := Cl.Prev;
                     Found   : Boolean := False;
                  begin
                     --  Down to the bottoms by place, not by delimiter: one that
                     --  is spent no longer lies on the stack, and the stack's
                     --  indices rise with their places (as cmark-gfm's positions).
                     while Opener > Bottom and then Opener > Openers_Bottom (Which, Slot) loop
                        pragma Loop_Invariant (Opener < Closer);
                        pragma Loop_Variant (Decreases => Opener);
                        declare
                           Op       : constant Delimiter := C.Delims (Opener);
                           Odd      : constant Boolean :=
                             (Cl.Can_Open or else Op.Can_Close) and then Cl.Initial mod 3 /= 0
                             and then (Op.Initial mod 3 + Cl.Initial mod 3) mod 3 = 0;
                        begin
                           if Op.Ch = Cl.Ch and then Op.Can_Open and then not Odd then
                              Found := True;
                              exit;
                           end if;
                        end;
                        Opener := C.Delims (Opener).Prev;
                     end loop;
                     if Found and then Tilde then
                        --  As cmark-gfm's strikethrough: runs of one length
                        --  make it, of two lengths nothing; either way the
                        --  opener, the closer and every delimiter between
                        --  them are spent.
                        declare
                           O_Node    : constant Inline_Id := C.Delims (Opener).Node;
                           C_Node    : constant Inline_Id := C.Delims (Closer).Node;
                           Following : constant Natural := C.Delims (Closer).Next;
                           Same      : constant Boolean := C.Delims (Opener).Count = C.Delims (Closer).Count;
                           E         : Inline_Id := No_Inline;
                           K         : Natural := Closer;
                        begin
                           if Same then
                              New_Node (Strikethrough, 1, 0, E);
                              if E = No_Inline then
                                 pragma Assert (C.Count >= Count_At_Start);
                                 return;
                              end if;
                              Wrap (O_Node, C_Node, E);
                              Unlink (O_Node);
                              Unlink (C_Node);
                           end if;
                           while K /= 0 and then K /= Opener loop
                              pragma Loop_Invariant
                                (Ready and then K <= Closer and then Closer <= Delim_Used
                                 and then Opener < Closer
                                 and then C.Count >= C.Count'Loop_Entry
                                 and then Delim_Used = Delim_Used'Loop_Entry
                                 and then Brack_Top = Brack_Top'Loop_Entry
                                 and then (for all Which in Run_Char =>
                                             (for all Slot in 0 .. 5 =>
                                                Openers_Bottom (Which, Slot) <= Delim_Used)));
                              pragma Loop_Variant (Decreases => K);
                              declare
                                 Below : constant Natural := C.Delims (K).Prev;
                              begin
                                 Remove_Delimiter (K);
                                 K := Below;
                              end;
                           end loop;
                           Remove_Delimiter (Opener);
                           --  Spent: the count is what the closing loop's variant reads.
                           C.Delims (Closer).Count := 0;
                           Closer := Following;
                        end;
                     elsif Found then
                        declare
                           Use_Count : constant Positive :=
                             (if C.Delims (Closer).Count >= 2 and then C.Delims (Opener).Count >= 2 then 2 else 1);
                           O_Node    : constant Inline_Id := C.Delims (Opener).Node;
                           C_Node    : constant Inline_Id := C.Delims (Closer).Node;
                           E         : Inline_Id;
                        begin
                           --  The delimiters' counts and their text are at least
                           --  Use_Count long; the bounds only say so to the proof.
                           C.Delims (Opener).Count :=
                             C.Delims (Opener).Count - Natural'Min (C.Delims (Opener).Count, Use_Count);
                           C.Delims (Closer).Count :=
                             C.Delims (Closer).Count - Natural'Min (C.Delims (Closer).Count, Use_Count);
                           C.Nodes (O_Node).Last :=
                             C.Nodes (O_Node).Last - Natural'Min (C.Nodes (O_Node).Last, Use_Count);
                           if C.Nodes (C_Node).First <= Positive'Last - 2 then
                              C.Nodes (C_Node).First := C.Nodes (C_Node).First + Use_Count;
                           end if;
                           New_Node ((if Use_Count = 2 then Strong else Emphasis), 1, 0, E);
                           if E = No_Inline then
                              pragma Assert (C.Count >= Count_At_Start);
                              return;
                           end if;
                           Wrap (O_Node, C_Node, E);
                           --  The delimiters between them are spent.
                           declare
                              K : Natural := C.Delims (Closer).Prev;
                           begin
                              while K /= 0 and then K /= Opener loop
                                 pragma Loop_Invariant
                                   (Ready and then K < Closer and then Closer <= Delim_Used
                                    and then C.Count = C.Count'Loop_Entry
                                    and then (for all X in C.Delims'Range =>
                                                C.Delims (X).Count = C.Delims'Loop_Entry (X).Count)
                                    and then O_Node in 1 .. C.Count and then C_Node in 1 .. C.Count);
                                 pragma Loop_Variant (Decreases => K);
                                 declare
                                    Below : constant Natural := C.Delims (K).Prev;
                                 begin
                                    Remove_Delimiter (K);
                                    K := Below;
                                 end;
                              end loop;
                           end;
                           if C.Delims (Opener).Count = 0 then
                              Unlink (O_Node);
                              Remove_Delimiter (Opener);
                           end if;
                           if C.Delims (Closer).Count = 0 then
                              declare
                                 Following : constant Natural := C.Delims (Closer).Next;
                              begin
                                 Unlink (C_Node);
                                 Remove_Delimiter (Closer);
                                 Closer := Following;
                              end;
                           end if;
                        end;
                     else
                        Openers_Bottom (Which, Slot) := Cl.Prev;
                        declare
                           Following : constant Natural := Cl.Next;
                        begin
                           if not Cl.Can_Open then
                              Remove_Delimiter (Closer);
                           end if;
                           Closer := Following;
                        end;
                     end if;
                  end;
               end if;
            end loop;
            --  Every delimiter above Bottom is now text.
            while Delim_Top /= 0 and then Delim_Top /= Bottom loop
               pragma Loop_Invariant (Ready and then Delim_Used = Delim_Used'Loop_Entry
                                      and then Brack_Top = Brack_Top'Loop_Entry
                                      and then C.Count >= C.Count'Loop_Entry);
               pragma Loop_Variant (Decreases => Delim_Top);
               declare
                  Below : constant Natural := C.Delims (Delim_Top).Prev;
               begin
                  Remove_Delimiter (Delim_Top);
                  Delim_Top := Below;
               end;
            end loop;
         end Process_Emphasis;

         --  The steps of the parse: each reads from I, and moves it on or
         --  runs out of room.
         procedure Delimiter_Run
         with Pre  => Ready and then I in First .. Last,
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            Ch     : constant Character := C.Text (I);
            Start  : constant Positive := I;
            N      : Inline_Id;
         begin
            while I <= Last and then C.Text (I) = Ch loop
               pragma Loop_Invariant (I in Start .. Last);
               pragma Loop_Variant (Increases => I);
               I := I + 1;
            end loop;
            declare
               --  For '*' and '_', tildes beside the run are passed over, as
               --  cmark-gfm does once strikethrough is on: what is beyond them
               --  (or the line's edge) is what flanks it.
               Back : Positive := Start;
               Fore : Positive := I;
            begin
               if Ch /= '~' then
                  while Back > First and then C.Text (Back - 1) = '~' loop
                     pragma Loop_Invariant (Back in First + 1 .. Start);
                     pragma Loop_Variant (Decreases => Back);
                     Back := Back - 1;
                  end loop;
                  while Fore <= Last and then C.Text (Fore) = '~' loop
                     pragma Loop_Invariant (Fore in I .. Last);
                     pragma Loop_Variant (Increases => Fore);
                     Fore := Fore + 1;
                  end loop;
               end if;
               declare
                  P_Before : constant Code_Point := Before (Back, First);
                  P_After  : constant Code_Point := After (Fore, Last);
                  Left     : constant Boolean :=
                    not Is_Space_Point (P_After)
                    and then (not Is_Punct_Point (P_After) or else Is_Space_Point (P_Before)
                              or else Is_Punct_Point (P_Before));
                  Right    : constant Boolean :=
                    not Is_Space_Point (P_Before)
                    and then (not Is_Punct_Point (P_Before) or else Is_Space_Point (P_After)
                              or else Is_Punct_Point (P_After));
                  --  A run of more than two tildes is text (cmark-gfm's strikethrough).
                  Tilde_Run : constant Boolean := Ch = '~' and then I - Start <= 2;
                  Opens    : constant Boolean :=
                    (if Ch = '~' then Tilde_Run and then Left
                     elsif Ch = '*' then Left else Left and then (not Right or else Is_Punct_Point (P_Before)));
                  Closes   : constant Boolean :=
                    (if Ch = '~' then Tilde_Run and then Right
                     elsif Ch = '*' then Right else Right and then (not Left or else Is_Punct_Point (P_After)));
               begin
                  New_Node (Text, Start, I - 1, N);
                  if N = No_Inline then
                     return;
                  end if;
                  Append_Child (Root, N);
                  if (Opens or else Closes) and then Delim_Used >= C.Delims'Last then
                     Full := True;   --  never: Stack_Room is enough
                     C.Result := Out_Of_Room;
                  elsif Opens or else Closes then
                     Delim_Used := Delim_Used + 1;
                     C.Delims (Delim_Used) :=
                       (Node => N, Ch => Ch, Count => I - Start, Initial => I - Start, Can_Open => Opens,
                        Can_Close => Closes, Prev => Delim_Top, Next => 0);
                     if Delim_Top /= 0 then
                        C.Delims (Delim_Top).Next := Delim_Used;
                     end if;
                     Delim_Top := Delim_Used;
                  end if;
               end;
            end;
         end Delimiter_Run;

         procedure Open_Bracket (Image : Boolean)
         with Pre  => Ready and then I in First .. Last and then (if Image then I < Last),
              Post => Ready and then I in I'Old .. Last + 1 and then (if I = I'Old then Full)
         is
            N : Inline_Id;
         begin
            New_Node (Text, I, I + (if Image then 1 else 0), N);
            if N = No_Inline then
               return;
            end if;
            Append_Child (Root, N);
            I := I + (if Image then 2 else 1);
            if Brack_Top >= C.Brackets'Last then
               Full := True;   --  never: Stack_Room is enough
               C.Result := Out_Of_Room;
               return;
            end if;
            if Brack_Top > 0 then
               C.Brackets (Brack_Top).Bracket_After := True;
            end if;
            Brack_Top := Brack_Top + 1;
            C.Brackets (Brack_Top) := (Node => N, Image => Image, Active => True, Bracket_After => False,
                                       After => I, Bottom => Delim_Top);
         end Open_Bracket;

         procedure Close_Bracket
         with Pre  => Ready and then I in First .. Last,
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            Start   : constant Positive := I;
            Matched : Boolean := False;
            DF, TF  : Positive := 1;
            DL, TL  : Natural := 0;
            Titled  : Boolean := False;
         begin
            I := I + 1;
            if Brack_Top = 0 then
               Add (Text, Start, Start);
               return;
            end if;
            if not C.Brackets (Brack_Top).Active then
               Brack_Top := Brack_Top - 1;
               Add (Text, Start, Start);
               return;
            end if;
            --  An inline link: ( destination title ).
            if I <= Last and then C.Text (I) = '(' then
               declare
                  J  : Positive := I + 1;
                  Ok : Boolean;
               begin
                  Skip_Spaces_Newline (C.Text, J, Last);
                  Destination (C.Text, J, Last, DF, DL, Ok);
                  if Ok then
                     declare
                        K : Positive := J;
                     begin
                        Skip_Spaces_Newline (C.Text, K, Last);
                        if K > J then
                           Title (C.Text, K, Last, TF, TL, Titled);
                           Skip_Spaces_Newline (C.Text, K, Last);
                        end if;
                        if K <= Last and then C.Text (K) = ')' then
                           Matched := True;
                           I := K + 1;
                        else
                           Titled := False;
                        end if;
                     end;
                  end if;
               end;
            end if;
            --  A reference: full, collapsed or shortcut.
            if not Matched then
               declare
                  N      : constant Natural := Label_Length (C.Text, I, Last);
                  LF     : Positive := 1;
                  LL     : Natural := 0;
                  Has    : Boolean := False;
                  R      : Natural;
               begin
                  if N > 2 then
                     LF := I + 1;
                     LL := I + N - 2;
                     Has := True;
                  elsif not C.Brackets (Brack_Top).Bracket_After then
                     LF := C.Brackets (Brack_Top).After;
                     LL := Start - 1;
                     Has := LL - LF + 1 <= Max_Label;
                  end if;
                  if Has then
                     Find_Reference (LF, LL, R);
                     if R /= 0 then
                        Matched := True;
                        DF := C.Refs (R).Dest_First;
                        DL := C.Refs (R).Dest_Last;
                        Titled := C.Refs (R).Has_Title;
                        TF := C.Refs (R).Title_First;
                        TL := C.Refs (R).Title_Last;
                        if N > 0 then
                           I := I + N;   --  past "[label]" or "[]"
                        end if;
                     end if;
                  end if;
               end;
            end if;
            if not Matched then
               Brack_Top := Brack_Top - 1;
               I := Start + 1;
               Add (Text, Start, Start);
               return;
            end if;
            pragma Assert (I in Start + 1 .. Last + 1);
            declare
               B : constant Bracket := C.Brackets (Brack_Top);
               L : Inline_Id;
            begin
               pragma Assert (Brack_Top >= 1 and then B.Node in 1 .. C.Count and then B.Bottom <= Delim_Used);
               New_Node ((if B.Image then Image else Link), 1, 0, L);
               if L = No_Inline then
                  return;
               end if;
               pragma Assert (B.Node in 1 .. C.Count and then Ready);
               Set_Link (L, DF, DL, Titled, TF, TL);
               Wrap (B.Node, No_Inline, L);
               Process_Emphasis (B.Bottom);
               Unlink (B.Node);
               Brack_Top := Brack_Top - 1;
               --  No link inside a link: the '[' openers before it are spent.
               if not B.Image then
                  for K in 1 .. Brack_Top loop
                     pragma Loop_Invariant (Ready);
                     if not C.Brackets (K).Image then
                        C.Brackets (K).Active := False;
                     end if;
                  end loop;
               end if;
            end;
         end Close_Bracket;

         procedure Backtick
         with Pre  => Ready and then I in First .. Last and then C.Text (I) = '`',
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            Start : constant Positive := I;
            N     : Natural := 0;
         begin
            while I <= Last and then C.Text (I) = '`' loop
               pragma Loop_Invariant (I in Start .. Last and then N = I - Start);
               pragma Loop_Variant (Increases => I);
               N := N + 1;
               I := I + 1;
            end loop;
            declare
               J : Positive := I;
            begin
               while J <= Last loop
                  pragma Loop_Invariant (J in I .. Last and then I in Start + 1 .. Last + 1);
                  pragma Loop_Variant (Increases => J);
                  if C.Text (J) = '`' then
                     declare
                        Run_Start : constant Positive := J;
                        M         : Natural := 0;
                     begin
                        while J <= Last and then C.Text (J) = '`' loop
                           pragma Loop_Invariant (J in Run_Start .. Last and then M = J - Run_Start);
                           pragma Loop_Variant (Increases => J);
                           M := M + 1;
                           J := J + 1;
                        end loop;
                        if M = N then
                           declare
                              F : Positive := I;
                              L : Natural := Run_Start - 1;
                              All_Space : Boolean := True;
                           begin
                              for K in F .. L loop
                                 if C.Text (K) not in ' ' | ASCII.LF then
                                    All_Space := False;
                                 end if;
                              end loop;
                              if not All_Space and then L > F and then C.Text (F) in ' ' | ASCII.LF
                                and then C.Text (L) in ' ' | ASCII.LF
                              then
                                 F := F + 1;
                                 L := L - 1;
                              end if;
                              Add (Code, F, L);
                              I := J;
                              return;
                           end;
                        end if;
                     end;
                  else
                     J := J + 1;
                  end if;
               end loop;
            end;
            Add (Text, Start, I - 1);   --  no closing run: the backticks are text
         end Backtick;

         procedure Ampersand
         with Pre  => Ready and then I in First .. Last,
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            One, Two : Code_Point;
            Length   : Natural;
         begin
            Reference_At (C.Text (I .. Last), I, One, Two, Length);
            if Length > 0 then
               Add_Char (One, Two);
               I := I + Length;
            else
               Add (Text, I, I);
               I := I + 1;
            end if;
         end Ampersand;

         --  An autolink or raw HTML at '<'; else the '<' is text.
         procedure Angle
         with Pre  => Ready and then I in First .. Last,
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            J : constant Positive := I + 1;
         begin
            --  A URI autolink: a scheme of 2 to 32 characters, ':', then
            --  no spaces, controls, '<' or '>'.
            if J <= Last and then Is_ASCII_Letter (C.Text (J)) then
               declare
                  K : Positive := J + 1;
               begin
                  while K <= Last and then K - J < 32
                    and then (Is_ASCII_Alphanumeric (C.Text (K)) or else C.Text (K) in '+' | '.' | '-')
                  loop
                     pragma Loop_Invariant (K in J + 1 .. Last);
                     pragma Loop_Variant (Increases => K);
                     K := K + 1;
                  end loop;
                  if K - J >= 2 and then K <= Last and then C.Text (K) = ':' then
                     declare
                        M : Positive := K + 1;
                     begin
                        while M <= Last and then C.Text (M) not in '<' | '>' | ' '
                          and then Character'Pos (C.Text (M)) >= 32 and then Character'Pos (C.Text (M)) /= 127
                        loop
                           pragma Loop_Invariant (M in K + 1 .. Last);
                           pragma Loop_Variant (Increases => M);
                           M := M + 1;
                        end loop;
                        if M <= Last and then C.Text (M) = '>' then
                           declare
                              L : Inline_Id;
                              T : Inline_Id;
                           begin
                              New_Node (Link, 1, 0, L);
                              New_Node (Text, J, M - 1, T);
                              if L /= No_Inline and then T /= No_Inline then
                                 C.Nodes (L).Dest_First := J;
                                 C.Nodes (L).Dest_Last := M - 1;
                                 C.Nodes (L).Autolink := True;
                                 Append_Child (Root, L);
                                 Append_Child (L, T);
                              end if;
                              I := M + 1;
                              return;
                           end;
                        end if;
                     end;
                  end if;
               end;
            end if;
            --  An email autolink.
            declare
               K : Positive := J;
            begin
               while K <= Last and then (Is_ASCII_Alphanumeric (C.Text (K))
                                         or else C.Text (K) in '.' | '!' | '#' | '$' | '%' | '&' | ''' | '*' | '+' | '/'
                                           | '=' | '?' | '^' | '_' | '`' | '{' | '|' | '}' | '~' | '-')
               loop
                  pragma Loop_Invariant (K in J .. Last);
                  pragma Loop_Variant (Increases => K);
                  K := K + 1;
               end loop;
               if K > J and then K <= Last and then C.Text (K) = '@' then
                  declare
                     M     : Positive := K + 1;
                     Good  : Boolean := True;
                     Parts : Boolean := False;   --  a label was read
                  begin
                     --  Labels of letters, digits and inner hyphens, at most
                     --  63 long, joined by dots.
                     loop
                        pragma Loop_Invariant (M in K + 1 .. Last + 1);
                        pragma Loop_Variant (Increases => M);
                        declare
                           S : constant Positive := M;
                        begin
                           while M <= Last and then (Is_ASCII_Alphanumeric (C.Text (M)) or else C.Text (M) = '-') loop
                              pragma Loop_Invariant (M in S .. Last);
                              pragma Loop_Variant (Increases => M);
                              M := M + 1;
                           end loop;
                           if M = S or else M - S > 63 or else C.Text (S) = '-' or else C.Text (M - 1) = '-' then
                              Good := False;
                              exit;
                           end if;
                           Parts := True;
                           exit when M > Last or else C.Text (M) /= '.';
                           M := M + 1;
                        end;
                     end loop;
                     if Good and then Parts and then M <= Last and then C.Text (M) = '>' then
                        declare
                           L : Inline_Id;
                           T : Inline_Id;
                        begin
                           New_Node (Link, 1, 0, L);
                           New_Node (Text, J, M - 1, T);
                           if L /= No_Inline and then T /= No_Inline then
                              C.Nodes (L).Dest_First := J;
                              C.Nodes (L).Dest_Last := M - 1;
                              C.Nodes (L).Autolink := True;
                              C.Nodes (L).Mail := True;
                              Append_Child (Root, L);
                              Append_Child (L, T);
                           end if;
                           I := M + 1;
                           return;
                        end;
                     end if;
                  end;
               end if;
            end;
            --  Raw HTML.
            declare
               E : Natural := 0;
            begin
               if Tags.Starts_With (C.Text, I, Last, "<!-->") then
                  E := I + 4;
               elsif Tags.Starts_With (C.Text, I, Last, "<!--->") then
                  E := I + 5;
               elsif Tags.Starts_With (C.Text, I, Last, "<!--") then
                  if not Missing (Comment) then
                     for K in I + 4 .. Last - 2 loop
                        if C.Text (K .. K + 2) = "-->" then
                           E := K + 2;
                           exit;
                        end if;
                     end loop;
                     Missing (Comment) := E = 0;
                  end if;
               elsif Tags.Starts_With (C.Text, I, Last, "<?") then
                  if not Missing (Instruction) then
                     for K in I + 2 .. Last - 1 loop
                        if C.Text (K .. K + 1) = "?>" then
                           E := K + 1;
                           exit;
                        end if;
                     end loop;
                     Missing (Instruction) := E = 0;
                  end if;
               elsif Tags.Starts_With (C.Text, I, Last, "<![CDATA[") then
                  if not Missing (CDATA) then
                     for K in I + 9 .. Last - 2 loop
                        if C.Text (K .. K + 2) = "]]>" then
                           E := K + 2;
                           exit;
                        end if;
                     end loop;
                     Missing (CDATA) := E = 0;
                  end if;
               elsif J <= Last and then C.Text (J) = '!' and then J < Last and then Is_ASCII_Letter (C.Text (J + 1))
               then
                  if not Missing (Declaration) then
                     for K in J + 2 .. Last loop
                        if C.Text (K) = '>' then
                           E := K;
                           exit;
                        end if;
                     end loop;
                     Missing (Declaration) := E = 0;
                  end if;
               elsif J <= Last and then C.Text (J) = '/' then
                  E := Tags.Closing_Tag (C.Text, I, Last);
               else
                  E := Tags.Open_Tag (C.Text, I, Last);
               end if;
               if E > 0 then
                  Add (Raw_HTML, I, E);
                  I := E + 1;
                  return;
               end if;
            end;
            Add (Text, I, I);
            I := I + 1;
         end Angle;

         procedure Line_Feed
         with Pre  => Ready and then I in First .. Last,
              Post => Ready and then I in I'Old + 1 .. Last + 1
         is
            Spaces : Natural := 0;
            L      : constant Inline_Id := C.Nodes (Root).Last_Child;
         begin
            while I - Spaces > First and then C.Text (I - Spaces - 1) = ' ' loop
               pragma Loop_Invariant (Spaces < I - First);
               pragma Loop_Variant (Increases => Spaces);
               Spaces := Spaces + 1;
            end loop;
            --  The spaces that end the line are not shown.
            if L in 1 .. C.Count and then C.Nodes (L).Kind = Text and then C.Nodes (L).Last = I - 1 then
               C.Nodes (L).Last := Natural'Max (C.Nodes (L).First - 1, C.Nodes (L).Last - Spaces);
            end if;
            Add ((if Spaces >= 2 then Hard_Break else Soft_Break), I, I);
            I := I + 1;
            while I <= Last and then C.Text (I) = ' ' loop
               pragma Loop_Invariant (I in I'Loop_Entry .. Last);
               pragma Loop_Variant (Increases => I);
               I := I + 1;
            end loop;
         end Line_Feed;

         function Special (Ch : Character) return Boolean
         is (Ch in ASCII.LF | '\' | '`' | '*' | '_' | '~' | '[' | ']' | '!' | '&' | '<' | ASCII.NUL);

      begin
         Delim_Top := 0;
         Delim_Used := 0;
         Brack_Top := 0;
         while I <= Last and then not Full loop
            pragma Loop_Invariant (Ready and then I in First .. Last);
            pragma Loop_Variant (Increases => I);
            declare
               Before : constant Positive := I with Ghost;
            begin
               case C.Text (I) is
                  when ASCII.LF =>
                     Line_Feed;
                     pragma Assert (I > Before or else Full);
                  when '\' =>
                     if I < Last and then C.Text (I + 1) = ASCII.LF then
                        Add (Hard_Break, I, I);
                        I := I + 2;
                        while I <= Last and then C.Text (I) = ' ' loop
                           pragma Loop_Invariant (I in First + 2 .. Last and then I >= I'Loop_Entry);
                           pragma Loop_Variant (Increases => I);
                           I := I + 1;
                        end loop;
                     elsif I < Last and then Is_Escapable (C.Text (I + 1)) then
                        Add (Text, I + 1, I + 1);
                        I := I + 2;
                     else
                        Add (Text, I, I);
                        I := I + 1;
                     end if;
                  when '`' =>
                     Backtick;
                     pragma Assert (I > Before or else Full);
                  when '*' | '_' | '~' =>
                     Delimiter_Run;
                     pragma Assert (I > Before or else Full);
                  when '[' =>
                     Open_Bracket (Image => False);
                     pragma Assert (I > Before or else Full);
                  when '!' =>
                     if I < Last and then C.Text (I + 1) = '[' then
                        Open_Bracket (Image => True);
                     else
                        Add (Text, I, I);
                        I := I + 1;
                     end if;
                  when ']' =>
                     Close_Bracket;
                     pragma Assert (I > Before or else Full);
                  when '&' =>
                     Ampersand;
                     pragma Assert (I > Before or else Full);
                  when '<' =>
                     Angle;
                     pragma Assert (I > Before or else Full);
                  when ASCII.NUL =>
                     Add_Char (Replacement);
                     I := I + 1;
                  when others =>
                     declare
                        Start : constant Positive := I;
                     begin
                        while I <= Last and then not Special (C.Text (I)) loop
                           pragma Loop_Invariant (I in Start .. Last);
                           pragma Loop_Variant (Increases => I);
                           I := I + 1;
                        end loop;
                        --  Spaces before a line feed are left for it to judge.
                        Add (Text, Start, I - 1);
                     end;
               end case;
               pragma Assert (I > Before or else Full);
            end;
            --  Out of room, a step may not move (a bracket with no room on
            --  its stack); the reading stops here.
            exit when Full;
         end loop;
         Process_Emphasis (0);
      end Parse;

      ---------------------------------------------------------- copying

      --  The block's lines into Text, without the spaces and tabs that
      --  begin each and end the last, joined by line feeds.
      procedure Copy (N : Node; First : out Positive; Last : out Natural)
      with Pre  => Sound and then Source'Last < Positive'Last,
           Post => Sound and then First = C.Text_Used'Old + 1 and then Last in First - 1 .. C.Text_Used
                   and then C.Count = C.Count'Old
      is
      begin
         First := C.Text_Used + 1;
         for K in N.First_Line .. N.Last_Line loop
            pragma Loop_Invariant (Sound and then C.Text_Used >= First - 1 and then C.Count = C.Count'Loop_Entry);
            --  The lines a node names are D's, in Source (Blocks proves it;
            --  here it is only checked).
            exit when K not in D.Lines'Range;
            declare
               L : constant Line := D.Lines (K);
               F : Positive := L.First;
            begin
               while F <= L.Last and then F in Source'Range and then Is_Space_Or_Tab (Source (F)) loop
                  pragma Loop_Invariant (F >= L.First);
                  pragma Loop_Variant (Increases => F);
                  F := F + 1;
               end loop;
               if K > N.First_Line then
                  if C.Text_Used >= C.Text'Last then
                     Full := True;
                     C.Result := Out_Of_Room;
                     Last := C.Text_Used;
                     return;
                  end if;
                  C.Text_Used := C.Text_Used + 1;
                  C.Text (C.Text_Used) := ASCII.LF;
               end if;
               if L.Last >= F and then F >= Source'First and then L.Last <= Source'Last then
                  if L.Last - F + 1 > C.Text'Last - C.Text_Used then
                     Full := True;
                     C.Result := Out_Of_Room;
                     Last := C.Text_Used;
                     return;
                  end if;
                  C.Text (C.Text_Used + 1 .. C.Text_Used + (L.Last - F + 1)) := Source (F .. L.Last);
                  C.Text_Used := C.Text_Used + (L.Last - F + 1);
               end if;
            end;
         end loop;
         Last := C.Text_Used;
         while Last >= First and then C.Text (Last) in ' ' | ASCII.HT loop
            pragma Loop_Invariant (Last in First .. C.Text_Used);
            pragma Loop_Variant (Decreases => Last);
            Last := Last - 1;
         end loop;
      end Copy;

      --  A pipe table's rows and their cells, each cell's inlines read from
      --  its text with a backslash before a pipe left out (cmark-gfm does
      --  so even in a code span).
      procedure Read_Table (B : Node_Id)
      with Pre  => Sound and then B in D.Nodes'Range and then Source'Last < Positive'Last,
           Post => Sound
      is
         N    : constant Node := D.Nodes (B);
         Root : Inline_Id;
      begin
         New_Node (Container, 1, 0, Root);
         if Root = No_Inline or else B not in C.Root_Of'Range then
            return;
         end if;
         C.Root_Of (B) := Root;
         for K in N.First_Line .. N.Last_Line loop
            pragma Loop_Invariant (Sound);
            exit when Full or else K not in D.Lines'Range or else Root not in 1 .. C.Count;
            --  Every line but the delimiter row, the second.
            if not (K > N.First_Line and then K - 1 = N.First_Line)
              and then D.Lines (K).First in Source'Range and then D.Lines (K).Last <= Source'Last
            then
               declare
                  L     : constant Line := D.Lines (K);
                  I     : Positive := Pipe_Tables.Row_Start (Source, L.First, L.Last);
                  Row   : Inline_Id;
                  Cell  : Inline_Id;
                  CF    : Positive;
                  CL    : Natural;
                  Found : Boolean;
                  TF    : Positive;
               begin
                  New_Node (Table_Row, 1, 0, Row);
                  exit when Row = No_Inline;
                  Append_Child (Root, Row);
                  for Column in 1 .. N.Columns loop
                     pragma Loop_Invariant (Sound and then I >= Source'First);
                     exit when Row not in 1 .. C.Count;
                     Pipe_Tables.Next_Cell (Source, L.Last, I, CF, CL, Found);
                     exit when not Found;
                     if CL - CF + 1 > C.Text'Last - C.Text_Used then
                        Full := True;
                        C.Result := Out_Of_Room;
                        return;
                     end if;
                     TF := C.Text_Used + 1;
                     for J in CF .. CL loop
                        pragma Loop_Invariant (Sound and then C.Text_Used in TF - 1 .. TF - 1 + (J - CF));
                        if not (Source (J) = '\' and then J < CL and then Source (J + 1) = '|') then
                           C.Text_Used := C.Text_Used + 1;
                           C.Text (C.Text_Used) := Source (J);
                        end if;
                     end loop;
                     declare
                        TL : constant Natural := C.Text_Used;   --  the cell's text, TF .. TL
                     begin
                        pragma Assert (TF <= TL + 1 and then TL <= C.Max_Text);
                        New_Node (Table_Cell, TF, TL, Cell);
                        exit when Cell = No_Inline;
                        C.Nodes (Cell).Dest_First := CF;
                        C.Nodes (Cell).Dest_Last := CL;
                        Append_Child (Row, Cell);
                        Parse (Cell, TF, TL);
                     end;
                  end loop;
               end;
            end if;
         end loop;
      end Read_Table;

      type Span is record
         First : Positive := 1;
         Last  : Natural := 0;
      end record;
      type Span_Array is array (Node_Id range <>) of Span;
      Spans : Span_Array (1 .. D.Count);

   begin
      C.Count := 0;
      C.Text_Used := 0;
      C.Ref_Count := 0;
      C.Labels_Used := 0;
      C.Result := Read;
      C.Root_Of := [others => No_Inline];
      C.Hidden := [others => False];
      C.Task_Of := [others => No_Task];
      C.Task_At := [others => 0];

      --  The task items, as the block parser found them.
      for B in 1 .. D.Count loop
         exit when B > C.Max_Blocks;
         declare
            At_Box : constant Natural := D.Nodes (B).Task_At;
         begin
            if D.Nodes (B).Kind = Item and then At_Box in Source'Range and then At_Box < Source'Last then
               C.Task_Of (B) := (if Source (At_Box + 1) = ' ' then Unticked else Ticked);
               C.Task_At (B) := At_Box;
            end if;
         end;
      end loop;

      --  First the text of every paragraph and heading, and the
      --  definitions at the start of paragraphs (a link may use one that
      --  comes after it).
      for B in 1 .. D.Count loop
         pragma Loop_Invariant
           (Sound and then (for all X in Spans'Range =>
                              Spans (X).Last <= C.Max_Text and then Spans (X).First <= Spans (X).Last + 1));
         exit when Full;
         if D.Nodes (B).Kind in Paragraph | Heading then
            Copy (D.Nodes (B), Spans (B).First, Spans (B).Last);
            if D.Nodes (B).Kind = Paragraph or else D.Nodes (B).Setext then
               Definitions (Spans (B).First, Spans (B).Last);
               if Spans (B).First > Spans (B).Last and then D.Nodes (B).Kind = Paragraph then
                  C.Hidden (B) := True;
               end if;
            end if;
         end if;
      end loop;

      --  Then their inlines.
      for B in 1 .. D.Count loop
         pragma Loop_Invariant
           (Sound and then (for all X in Spans'Range =>
                              Spans (X).Last <= C.Max_Text and then Spans (X).First <= Spans (X).Last + 1));
         exit when Full;
         if D.Nodes (B).Kind in Paragraph | Heading and then not C.Hidden (B) then
            declare
               Root : Inline_Id;
            begin
               New_Node (Container, 1, 0, Root);
               exit when Root = No_Inline;
               C.Root_Of (B) := Root;
               Parse (Root, Spans (B).First, Spans (B).Last);
            end;
         elsif D.Nodes (B).Kind = Pipe_Table then
            Read_Table (B);
         end if;
      end loop;
   end Read;

end Libellus.Inlines;
