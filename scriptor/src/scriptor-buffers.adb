with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Scriptor.Buffers with SPARK_Mode is

   use Scriptor.Texts;
   package Logs renames Scriptor.Undo_Logs;

   --  Bytes Low .. High of the text, keeping their places as their bounds.
   function Slice (T : Scriptor.Texts.Text; Low : Positive; High : Natural) return String is
   begin
      if High < Low then
         return "";   --  as Unbounded_String's Slice, which this one replaced
      end if;
      return R : String (Low .. High) do
         R := Scriptor.Texts.Slice (T, Low, High);
      end return;
   end Slice;

   LF : constant Character := Character'Val (10);

   function Is_Continuation (C : Character) return Boolean
   is (Character'Pos (C) in 16#80# .. 16#BF#);

   function Text (B : Buffer) return String is (To_String (B.Data));
   function Length (B : Buffer) return Natural is (Scriptor.Texts.Length (B.Data));
   function Cursor (B : Buffer) return Natural is (B.Cursor);
   function Anchor (B : Buffer) return Natural is (B.Anchor);
   function Has_Selection (B : Buffer) return Boolean is (B.Cursor /= B.Anchor);
   function Selection_First (B : Buffer) return Natural is (Natural'Min (B.Cursor, B.Anchor));
   function Selection_Last (B : Buffer) return Natural is (Natural'Max (B.Cursor, B.Anchor));
   function Selected (B : Buffer) return String
   is (Slice (B.Data, Selection_First (B) + 1, Selection_Last (B)));
   function Modified (B : Buffer) return Boolean is (B.Edits /= B.Saved_At);
   function Version (B : Buffer) return Natural is (B.Changes);

   procedure Load (B : in out Buffer; Text : String) is
   begin
      Set (B.Data, Text);
      B.Cursor := 0;
      B.Anchor := 0;
      B.Has_Goal := False;
      Logs.Clear (B.History);
      B.Joined_Next := False;
      B.Last_Change := None;
      B.Next_Edit := B.Next_Edit + 1;
      B.Edits := B.Next_Edit;
      B.Saved_At := B.Edits;
      B.Changes := B.Changes + 1;
   end Load;

   procedure Mark_Saved (B : in out Buffer) is
   begin
      B.Saved_At := B.Edits;
      B.Last_Change := None;   --  what is typed next is undone apart
   end Mark_Saved;

   ------------------------------------------------------------ positions

   --  The start of the character before P, and the end of the one after.
   function Before (B : Buffer; P : Natural) return Natural is
      Q : Natural := P;
   begin
      if Q = 0 then
         return 0;
      end if;
      Q := Q - 1;
      while Q > 0 and then Is_Continuation (Element (B.Data, Q + 1)) loop
         pragma Loop_Variant (Decreases => Q);
         Q := Q - 1;
      end loop;
      return Q;
   end Before;

   function After (B : Buffer; P : Natural) return Natural is
      Q : Natural := P;
   begin
      if Q >= Length (B) then
         return Length (B);
      end if;
      Q := Q + 1;
      while Q < Length (B) and then Is_Continuation (Element (B.Data, Q + 1)) loop
         pragma Loop_Variant (Increases => Q);
         Q := Q + 1;
      end loop;
      return Q;
   end After;

   function Start_Of_Line (B : Buffer; P : Natural) return Natural is
      Q : Natural := P;
   begin
      while Q > 0 and then Element (B.Data, Q) /= LF loop
         pragma Loop_Variant (Decreases => Q);
         Q := Q - 1;
      end loop;
      return Q;
   end Start_Of_Line;

   function End_Of_Line (B : Buffer; P : Natural) return Natural is
      Q : Natural := P;
   begin
      while Q < Length (B) and then Element (B.Data, Q + 1) /= LF loop
         pragma Loop_Variant (Increases => Q);
         Q := Q + 1;
      end loop;
      --  A line ending in CR LF ends before the CR.
      if Q > Start_Of_Line (B, P) and then Element (B.Data, Q) = Character'Val (13) then
         Q := Q - 1;
      end if;
      return Q;
   end End_Of_Line;

   function Column_Of (B : Buffer; Position : Natural) return Natural is
      P     : constant Natural := Natural'Min (Position, Length (B));
      Count : Natural := 0;
   begin
      for Q in Start_Of_Line (B, P) + 1 .. P loop
         if not Is_Continuation (Element (B.Data, Q)) then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Column_Of;

   --  The position Column characters into the line starting at First,
   --  or the line's end.
   function At_Column (B : Buffer; First, Column : Natural) return Natural is
      Last : constant Natural := End_Of_Line (B, First);
      P    : Natural := First;
   begin
      for K in 1 .. Column loop
         exit when P >= Last;
         P := After (B, P);
      end loop;
      return Natural'Min (P, Last);
   end At_Column;

   function Line_Count (B : Buffer) return Positive is
      N : Positive := 1;
   begin
      for Q in 1 .. Length (B) loop
         if Element (B.Data, Q) = LF then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Line_Count;

   function Line_Of (B : Buffer; Position : Natural) return Positive is
      N : Positive := 1;
   begin
      for Q in 1 .. Natural'Min (Position, Length (B)) loop
         if Element (B.Data, Q) = LF then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Line_Of;

   function Line_First (B : Buffer; N : Positive) return Natural is
      Seen : Positive := 1;
   begin
      if N = 1 then
         return 0;
      end if;
      for Q in 1 .. Length (B) loop
         if Element (B.Data, Q) = LF then
            Seen := Seen + 1;
            if Seen = N then
               return Q;
            end if;
         end if;
      end loop;
      return Length (B);
   end Line_First;

   function Line_Last (B : Buffer; N : Positive) return Natural
   is (End_Of_Line (B, Line_First (B, N)));

   ---------------------------------------------------------------- moving

   procedure Go (B : in out Buffer; P : Natural; Extend : Boolean; Keep_Goal : Boolean := False) is
   begin
      B.Cursor := Natural'Min (P, Length (B));
      if not Extend then
         B.Anchor := B.Cursor;
      end if;
      if not Keep_Goal then
         B.Has_Goal := False;
      end if;
      B.Last_Change := None;
   end Go;

   procedure Left (B : in out Buffer; Extend : Boolean := False) is
   begin
      if Has_Selection (B) and then not Extend then
         Go (B, Selection_First (B), False);
      else
         Go (B, Before (B, B.Cursor), Extend);
      end if;
   end Left;

   procedure Right (B : in out Buffer; Extend : Boolean := False) is
   begin
      if Has_Selection (B) and then not Extend then
         Go (B, Selection_Last (B), False);
      else
         Go (B, After (B, B.Cursor), Extend);
      end if;
   end Right;

   procedure Vertical (B : in out Buffer; By : Integer; Extend : Boolean) is
      Line   : constant Positive := Line_Of (B, B.Cursor);
      Target : constant Integer := Line + By;
   begin
      if not B.Has_Goal then
         B.Goal := Column_Of (B, B.Cursor);
      end if;
      if Target < 1 then
         Go (B, 0, Extend);
      elsif Target > Line_Count (B) then
         Go (B, Length (B), Extend);
      else
         Go (B, At_Column (B, Line_First (B, Target), B.Goal), Extend, Keep_Goal => True);
         B.Has_Goal := True;
      end if;
   end Vertical;

   procedure Up (B : in out Buffer; Lines : Positive := 1; Extend : Boolean := False) is
   begin
      Vertical (B, -Lines, Extend);
   end Up;

   procedure Down (B : in out Buffer; Lines : Positive := 1; Extend : Boolean := False) is
   begin
      Vertical (B, Lines, Extend);
   end Down;

   procedure Line_Start (B : in out Buffer; Extend : Boolean := False) is
   begin
      Go (B, Start_Of_Line (B, B.Cursor), Extend);
   end Line_Start;

   procedure Line_End (B : in out Buffer; Extend : Boolean := False) is
   begin
      Go (B, End_Of_Line (B, B.Cursor), Extend);
   end Line_End;

   procedure Text_Start (B : in out Buffer; Extend : Boolean := False) is
   begin
      Go (B, 0, Extend);
   end Text_Start;

   procedure Text_End (B : in out Buffer; Extend : Boolean := False) is
   begin
      Go (B, Length (B), Extend);
   end Text_End;

   procedure Select_All (B : in out Buffer) is
   begin
      Go (B, 0, False);
      Go (B, Length (B), True);
   end Select_All;

   procedure Place (B : in out Buffer; Position : Natural; Extend : Boolean := False) is
      P : Natural := Natural'Min (Position, Length (B));
   begin
      while P > 0 and then P < Length (B) and then Is_Continuation (Element (B.Data, P + 1)) loop
         pragma Loop_Variant (Decreases => P);
         P := P - 1;
      end loop;
      Go (B, P, Extend);
   end Place;

   --------------------------------------------------------------- editing

   procedure Remember (B : in out Buffer; Kind : Kind_Of_Change) is
   begin
      --  Typing run on from typing is one step to undo, until a new line.
      if B.Joined_Next then
         B.Joined_Next := False;   --  joined to the step Untab_Lists kept
      elsif not (Kind = Typing and then B.Last_Change = Typing) then
         Logs.Start_Step (B.History, (B.Cursor, B.Anchor, B.Edits));
      end if;
      B.Last_Change := Kind;
      B.Next_Edit := B.Next_Edit + 1;
      B.Edits := B.Next_Edit;
      B.Changes := B.Changes + 1;
      B.Has_Goal := False;
   end Remember;

   --  Replace bytes First + 1 .. Last with S; the cursor after S.
   --  Bytes First + 1 .. Last become S, in the text and the undo log: as
   --  little as differs, so a step that rewrites every line keeps only
   --  what it changed.
   procedure Change_Text (B : in out Buffer; First, Last : Natural; S : String) is
      Old    : constant Natural := Last - First;   --  bytes First + 1 .. Last
      Same_1 : Natural := 0;   --  bytes alike at the start
      Same_2 : Natural := 0;   --  and at the end
   begin
      --  No copies on the stack: either may be the whole of a long document.
      while Same_1 < Old and then Same_1 < S'Length
        and then Element (B.Data, First + 1 + Same_1) = S (S'First + Same_1)
      loop
         Same_1 := Same_1 + 1;
      end loop;
      while Same_2 < Old - Same_1 and then Same_2 < S'Length - Same_1
        and then Element (B.Data, Last - Same_2) = S (S'Last - Same_2)
      loop
         Same_2 := Same_2 + 1;
      end loop;
      if Old - Same_1 - Same_2 > 0 or else S'Length - Same_1 - Same_2 > 0 then
         Logs.Record_Change (B.History, First + Same_1,
                             Scriptor.Texts.Slice (B.Data, First + Same_1 + 1, Last - Same_2),
                             S (S'First + Same_1 .. S'Last - Same_2));
         Scriptor.Texts.Replace (B.Data, First + Same_1, Last - Same_2, S (S'First + Same_1 .. S'Last - Same_2));
      end if;
   end Change_Text;

   procedure Replace (B : in out Buffer; First, Last : Natural; S : String; Kind : Kind_Of_Change) is
   begin
      Remember (B, Kind);
      Change_Text (B, First, Last, S);
      B.Cursor := First + S'Length;
      B.Anchor := B.Cursor;
   end Replace;

   procedure Insert (B : in out Buffer; S : String) is
      New_Line : constant Boolean := (for some C of S => C = LF);
   begin
      if S'Length = 0 and then not Has_Selection (B) then
         return;
      end if;
      Replace (B, Selection_First (B), Selection_Last (B), S,
               (if New_Line or else Has_Selection (B) or else S'Length > 4 then Other else Typing));
   end Insert;

   procedure Backspace (B : in out Buffer) is
   begin
      if Has_Selection (B) then
         Replace (B, Selection_First (B), Selection_Last (B), "", Other);
      elsif B.Cursor > 0 then
         Replace (B, Before (B, B.Cursor), B.Cursor, "", Other);
      end if;
   end Backspace;

   procedure Delete (B : in out Buffer) is
   begin
      if Has_Selection (B) then
         Replace (B, Selection_First (B), Selection_Last (B), "", Other);
      elsif B.Cursor < Length (B) then
         Replace (B, B.Cursor, After (B, B.Cursor), "", Other);
      end if;
   end Delete;

   procedure Cut (B : in out Buffer) is
   begin
      if Has_Selection (B) then
         Replace (B, Selection_First (B), Selection_Last (B), "", Other);
      end if;
   end Cut;

   --  A step undone or done again in the text, the cursor where it was.
   procedure Restore (B : in out Buffer; Undoing : Boolean) is
      Here : constant Logs.Mark := (B.Cursor, B.Anchor, B.Edits);
      Was  : Logs.Mark;
   begin
      if Undoing then
         Logs.Undo (B.History, B.Data, Here, Was);
      else
         Logs.Redo (B.History, B.Data, Here, Was);
      end if;
      B.Cursor := Natural'Min (Was.Cursor, Length (B));
      B.Anchor := Natural'Min (Was.Anchor, Length (B));
      B.Edits := Was.Version;
      B.Changes := B.Changes + 1;
      B.Last_Change := None;
      B.Has_Goal := False;
   end Restore;

   function Can_Undo (B : Buffer) return Boolean is (Logs.Can_Undo (B.History));
   function Can_Redo (B : Buffer) return Boolean is (Logs.Can_Redo (B.History));

   procedure Undo (B : in out Buffer) is
   begin
      if Can_Undo (B) then
         Restore (B, Undoing => True);
      end if;
   end Undo;

   procedure Redo (B : in out Buffer) is
   begin
      if Can_Redo (B) then
         Restore (B, Undoing => False);
      end if;
   end Redo;

   --------------------------------------------------------------- finding

   function Folded (C : Character) return Character
   is (if C in 'A' .. 'Z' then Character'Val (Character'Pos (C) + 32) else C);

   --  Does Pattern match bytes P + 1 .. P + Pattern'Length, ending between characters?
   function Matches_At (B : Buffer; Pattern : String; P : Natural) return Boolean is
   begin
      if Pattern'Length = 0 or else Is_Continuation (Pattern (Pattern'First))
        or else P > Length (B) or else Pattern'Length > Length (B) - P
      then
         return False;
      end if;
      for K in 0 .. Pattern'Length - 1 loop
         if Folded (Element (B.Data, P + 1 + K)) /= Folded (Pattern (Pattern'First + K)) then
            return False;
         end if;
      end loop;
      return P + Pattern'Length = Length (B) or else not Is_Continuation (Element (B.Data, P + Pattern'Length + 1));
   end Matches_At;

   --  The matches, in order from the start, each after the one before it
   --  ends: what is counted, found and replaced. What Scan finds about
   --  Position: the first match starting at or after it, the last
   --  starting before it, the first and last of all (-1 for none), how
   --  many there are, how many start before Position, and whether one
   --  starts exactly there.
   type Scan_Result is record
      At_Or_After, Before_It, First, Last : Integer := -1;
      Total, Earlier : Natural := 0;
      Starts_There : Boolean := False;
   end record;

   function Scan (B : Buffer; Pattern : String; Position : Natural) return Scan_Result is
      R : Scan_Result;
      P : Natural := 0;
   begin
      if Pattern'Length = 0 then
         return R;
      end if;
      while P <= Length (B) and then Pattern'Length <= Length (B) - P loop
         if Matches_At (B, Pattern, P) then
            R.Total := R.Total + 1;
            if R.First < 0 then
               R.First := P;
            end if;
            R.Last := P;
            if P < Position then
               R.Earlier := R.Earlier + 1;
               R.Before_It := P;
            elsif R.At_Or_After < 0 then
               R.At_Or_After := P;
            end if;
            if P = Position then
               R.Starts_There := True;
            end if;
            P := P + Pattern'Length;
         else
            P := P + 1;
         end if;
      end loop;
      return R;
   end Scan;

   procedure Find (B : in out Buffer; Pattern : String; From : Natural; Backward : Boolean; Found : out Boolean) is
      R    : constant Scan_Result := Scan (B, Pattern, From);
      At_P : Integer;
   begin
      Found := False;
      if Backward then
         At_P := (if R.Before_It >= 0 then R.Before_It else R.Last);
      else
         At_P := (if R.At_Or_After >= 0 then R.At_Or_After else R.First);
      end if;
      if At_P >= 0 then
         B.Anchor := At_P;
         B.Cursor := At_P + Pattern'Length;
         B.Has_Goal := False;
         B.Last_Change := None;
         Found := True;
      end if;
   end Find;

   --  Is the selection one of the matches?
   function Selection_Matches (B : Buffer; Pattern : String) return Boolean
   is (Has_Selection (B) and then Selection_Last (B) - Selection_First (B) = Pattern'Length
       and then Matches_At (B, Pattern, Selection_First (B))
       and then Scan (B, Pattern, Selection_First (B)).Starts_There);

   procedure Find_Next (B : in out Buffer; Pattern : String; Backward : Boolean; Found : out Boolean) is
   begin
      if Backward then
         Find (B, Pattern, Selection_First (B), True, Found);
      else
         Find (B, Pattern, (if Selection_Matches (B, Pattern) then Selection_Last (B) else Selection_First (B)),
               False, Found);
      end if;
   end Find_Next;

   function Count_Matches (B : Buffer; Pattern : String) return Natural is (Scan (B, Pattern, 0).Total);

   function Match_Number (B : Buffer; Pattern : String) return Natural
   is (if Selection_Matches (B, Pattern) then Scan (B, Pattern, Selection_First (B)).Earlier + 1 else 0);

   procedure Replace_Found (B : in out Buffer; Pattern, By : String; Found : out Boolean) is
   begin
      if Selection_Matches (B, Pattern) then
         Replace (B, Selection_First (B), Selection_Last (B), By, Other);
         Find (B, Pattern, Cursor (B), False, Found);
      else
         Find_Next (B, Pattern, False, Found);
      end if;
   end Replace_Found;

   procedure Replace_All (B : in out Buffer; Pattern, By : String; Count : out Natural) is
      First : constant Integer := Scan (B, Pattern, 0).First;
      Built : Unbounded_String;   --  the span from the first match to the last, replaced
      P, Last : Natural;
   begin
      Count := 0;
      if First < 0 then
         return;
      end if;
      P := First;
      Last := First;
      while P <= Length (B) and then Pattern'Length <= Length (B) - P loop
         if Matches_At (B, Pattern, P) then
            Append (Built, By);
            Count := Count + 1;
            P := P + Pattern'Length;
            Last := P;
         else
            Append (Built, Element (B.Data, P + 1));
            P := P + 1;
         end if;
      end loop;
      --  Built ran on past the last match: only up to it is replaced.
      declare
         Span : constant String := To_String (Built);
         Keep : constant Natural := Span'Length - (P - Last);
      begin
         Replace (B, First, Last, Span (Span'First .. Span'First + Keep - 1), Other);
      end;
   end Replace_All;

   ------------------------------------------------------------ formatting

   function Is_Space (C : Character) return Boolean is (C = ' ' or else C = ASCII.HT);
   function Is_Word (C : Character) return Boolean
   is (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | ''' or else Character'Pos (C) >= 16#80#);

   --  Replace bytes First + 1 .. Last with S, then select S's bytes
   --  From .. To (counted from 1 in S; To < From for a bare cursor at From).
   procedure Replace_Selecting (B : in out Buffer; First, Last : Natural; S : String; From, To : Natural) is
   begin
      Replace (B, First, Last, S, Other);
      B.Anchor := First + From - 1;
      B.Cursor := Natural'Max (B.Anchor, First + To);
   end Replace_Selecting;

   --  The lines the selection touches: a selection ending at a line's
   --  start leaves that line out.
   procedure Touched (B : Buffer; First_Line, Last_Line : out Positive) is
   begin
      First_Line := Line_Of (B, Selection_First (B));
      Last_Line := Line_Of (B, Selection_Last (B));
      if Last_Line > First_Line and then Selection_Last (B) = Line_First (B, Last_Line) then
         Last_Line := Last_Line - 1;
      end if;
   end Touched;

   type Line_Array is array (Positive range <>) of Unbounded_String;

   --  In one pass over the text: finding each line's start from the
   --  text's start made this quadratic, and the toolbar asks it of the
   --  cursor's line at every frame.
   function Lines_Of (B : Buffer; First_Line, Last_Line : Positive) return Line_Array is
      R     : Line_Array (First_Line .. Last_Line);
      Line  : Positive := 1;
      Start : Natural := 0;   --  the position the line begins at
      Len   : constant Natural := Length (B);
   begin
      for Q in 1 .. Len + 1 loop
         if Q > Len or else Element (B.Data, Q) = LF then
            --  A CR before the LF stays with its line.
            if Line in R'Range then
               R (Line) := To_Unbounded_String (Slice (B.Data, Start + 1, Q - 1));
            end if;
            exit when Line >= Last_Line;
            Line := Line + 1;
            Start := Q;
         end if;
      end loop;
      return R;
   end Lines_Of;

   --  Lines in place of the text's lines From .. To.
   procedure Put_Range (B : in out Buffer; From, To : Positive; Lines : Line_Array; Keep_Selection : Boolean) is
      Joined : Unbounded_String;
      First  : constant Natural := Line_First (B, From);
      Last   : constant Natural :=
        (if To < Line_Count (B) then Line_First (B, To + 1) - 1 else Length (B));
   begin
      for N in Lines'Range loop
         Append (Joined, Lines (N));
         if N < Lines'Last then
            Append (Joined, LF);
         end if;
      end loop;
      declare
         S   : constant String := To_String (Joined);
         CR  : constant Natural := (if S'Length > 0 and then S (S'Last) = ASCII.CR then 1 else 0);
      begin
         if S = Slice (B.Data, First + 1, Last) then
            return;
         end if;
         if Keep_Selection then
            Replace_Selecting (B, First, Last, S, 1, S'Length - CR);
         else
            Replace_Selecting (B, First, Last, S, S'Length - CR + 1, 0);
         end if;
      end;
   end Put_Range;

   procedure Put_Lines (B : in out Buffer; Lines : Line_Array; Keep_Selection : Boolean) is
   begin
      Put_Range (B, Lines'First, Lines'Last, Lines, Keep_Selection);
   end Put_Lines;

   function Blank (L : String) return Boolean is (for all C of L => Is_Space (C) or else C = ASCII.CR);

   --  The marks at a line's start: up to three spaces, then a heading's
   --  #s, a list item's marker or a quote's >, and the space after.
   type Mark_Found is (No_Mark, Heading_Mark, Bullet_Mark, Number_Mark, Quote_Mark);

   procedure Leading (L : String; Kind : out Mark_Found; Text_From : out Positive; Level : out Heading_Level) is
      I : Positive := L'First;
   begin
      Kind := No_Mark;
      Text_From := L'First;
      Level := 0;
      while I <= L'Last and then I - L'First < 3 and then L (I) = ' ' loop
         pragma Loop_Variant (Increases => I);
         I := I + 1;
      end loop;
      if I > L'Last then
         return;
      end if;
      declare
         J : Positive := I;
      begin
         if L (I) = '#' then
            while J <= L'Last and then L (J) = '#' and then J - I < 7 loop
               pragma Loop_Variant (Increases => J);
               J := J + 1;
            end loop;
            if J - I <= 6 and then (J > L'Last or else Is_Space (L (J)) or else L (J) = ASCII.CR) then
               Kind := Heading_Mark;
               Level := Heading_Level (J - I);
            end if;
         elsif L (I) in '-' | '*' | '+' then
            J := I + 1;
            if J > L'Last or else Is_Space (L (J)) then
               Kind := Bullet_Mark;
            end if;
         elsif L (I) in '0' .. '9' then
            while J <= L'Last and then L (J) in '0' .. '9' and then J - I < 9 loop
               pragma Loop_Variant (Increases => J);
               J := J + 1;
            end loop;
            if J <= L'Last and then L (J) in '.' | ')' and then (J = L'Last or else Is_Space (L (J + 1))) then
               Kind := Number_Mark;
               J := J + 1;
            end if;
         elsif L (I) = '>' then
            Kind := Quote_Mark;
            J := I + 1;
         end if;
         if Kind /= No_Mark then
            if J <= L'Last and then Is_Space (L (J)) then
               J := J + 1;
            end if;
            Text_From := J;
         end if;
      end;
   end Leading;

   --  The line without a heading's or a list item's marks.
   function Bare (L : String) return String is
      Kind  : Mark_Found;
      From  : Positive;
      Level : Heading_Level;
   begin
      Leading (L, Kind, From, Level);
      return (if Kind in Heading_Mark | Bullet_Mark | Number_Mark then L (From .. L'Last) else L);
   end Bare;

   function Kind_Of (L : String) return Mark_Found is
      Kind  : Mark_Found;
      From  : Positive;
      Level : Heading_Level;
   begin
      Leading (L, Kind, From, Level);
      return Kind;
   end Kind_Of;

   ------------------------------------------------------------ lists

   --  The column after the first Bytes bytes of L, a tab going on to the
   --  next multiple of 4 as CommonMark counts it.
   function Column_After (L : String; Bytes : Natural) return Natural is
      C : Natural := 0;
   begin
      for I in L'First .. L'First + Bytes - 1 loop
         exit when I > L'Last;
         C := (if L (I) = ASCII.HT then C + 4 - C mod 4 else C + 1);
      end loop;
      return C;
   end Column_After;

   --  The spaces and tabs before L's text: in bytes, and as a column.
   function Lead_Bytes (L : String) return Natural is
      S : Natural := 0;
   begin
      while S < L'Length and then L (L'First + S) in ' ' | ASCII.HT loop
         pragma Loop_Variant (Increases => S);
         S := S + 1;
      end loop;
      return S;
   end Lead_Bytes;

   --  A line's marks as Libellus reads them inside the lists above it: in
   --  an item, a line's marks may stand up to three spaces past where the
   --  item's text begins, so a nested item can be indented any depth.
   --  Indent is the spaces before the marks; Text_From as in Leading.
   procedure Marks_In (A : Line_Array; N : Positive; Kind : out Mark_Found; Text_From : out Positive;
                       Level : out Heading_Level; Indent : out Natural; Inside : out Boolean)
   is
      Columns : array (1 .. 100) of Natural := [others => 0];   --  where open items' text begins
      Top     : Natural := 0;
   begin
      Kind := No_Mark;
      Level := 0;
      Indent := 0;
      Text_From := 1;
      Inside := False;
      for M in A'First .. N loop
         declare
            L  : constant String := To_String (A (M));
            Sb : constant Natural := Lead_Bytes (L);
            S  : constant Natural := Column_After (L, Sb);   --  a tab is to the next 4
         begin
            if not Blank (L) then
               --  Out of every item whose text this line does not reach.
               while Top > 0 and then S < Columns (Top) loop
                  pragma Loop_Variant (Decreases => Top);
                  Top := Top - 1;
               end loop;
            end if;
            if not Blank (L) or else M = N then
               declare
                  Base : constant Natural := (if Top > 0 then Columns (Top) else 0);
                  K    : Mark_Found := No_Mark;
                  F    : Positive := L'First;
                  Lv   : Heading_Level := 0;
               begin
                  if Sb < L'Length and then S >= Base and then S - Base <= 3 then
                     Leading (L (L'First + Sb .. L'Last), K, F, Lv);
                  end if;
                  if M = N then
                     Kind := K;
                     Text_From := (if K = No_Mark then L'First else F);
                     Level := Lv;
                     Indent := S;
                     Inside := Top > 0 or else K in Bullet_Mark | Number_Mark;
                     return;
                  end if;
                  if K in Bullet_Mark | Number_Mark and then Top < Columns'Last then
                     Top := Top + 1;
                     Columns (Top) := Column_After (L, F - L'First);
                  end if;
               end;
            end if;
         end;
      end loop;
   end Marks_In;

   --  The same, without whether the line is inside a list. Its contract
   --  keeps gnatprove 16.2 from inlining it into callers, where it stops
   --  on an internal error.
   procedure Marks_In (A : Line_Array; N : Positive; Kind : out Mark_Found; Text_From : out Positive;
                       Level : out Heading_Level; Indent : out Natural)
   with Global => null
   is
      Inside : Boolean;
   begin
      Marks_In (A, N, Kind, Text_From, Level, Indent, Inside);
   end Marks_In;

   function Is_Fence (L : String) return Boolean is
      I : Positive := L'First;
   begin
      while I <= L'Last and then L (I) = ' ' loop
         pragma Loop_Variant (Increases => I);
         I := I + 1;
      end loop;
      return I + 2 <= L'Last and then L (I .. I + 2) = "```";
   end Is_Fence;

   --  Before a list is edited, the tabs before the text of its lines are
   --  made spaces to the same column (what CommonMark reads them as), so
   --  the edit can count columns in bytes; so are the tabs of the lines
   --  the edit is to (those the selection touches), which become items.
   --  Fenced code is left alone. The change is undone with the edit after it.
   procedure Untab_Lists (B : in out Buffer) is
      A        : constant Line_Array := Lines_Of (B, 1, Line_Count (B));
      Out_Text : Unbounded_String;
      Changed  : Boolean := False;
      Fenced   : Boolean := False;
      Cursor   : Natural := B.Cursor;
      Anchor   : Natural := B.Anchor;
      Was_At   : Natural := 0;   --  where the line began in the old text
      Touch_First, Touch_Last : Positive;
   begin
      Touched (B, Touch_First, Touch_Last);
      if Ada.Strings.Fixed.Index (To_String (B.Data), "" & ASCII.HT) = 0 then
         return;
      end if;
      for M in A'Range loop
         declare
            L      : constant String := To_String (A (M));
            Sb     : constant Natural := Lead_Bytes (L);
            Kind   : Mark_Found;
            From   : Positive;
            Level  : Heading_Level;
            Indent : Natural;
            Inside : Boolean := False;
            New_At : constant Natural := Length (Out_Text);
            Tabbed : constant Boolean := (for some I in L'First .. L'First + Sb - 1 => L (I) = ASCII.HT);
            S      : constant Natural := Column_After (L, Sb);

            --  An old position on this line, in the new text.
            function Moved (P : Natural) return Natural
            is (if not Inside then New_At + (P - Was_At)
                elsif P - Was_At <= Sb then New_At + Column_After (L, P - Was_At)
                else New_At + S + (P - Was_At - Sb));
         begin
            if Is_Fence (L) then
               Fenced := not Fenced;
            elsif Tabbed and then not Blank (L) then
               if not Fenced then
                  Marks_In (A, M, Kind, From, Level, Indent, Inside);
               end if;
               --  The lines edited are, fenced or not: the edit counts in bytes.
               Inside := Inside or else M in Touch_First .. Touch_Last;
            end if;
            if B.Cursor in Was_At .. Was_At + L'Length then
               Cursor := Moved (B.Cursor);
            end if;
            if B.Anchor in Was_At .. Was_At + L'Length then
               Anchor := Moved (B.Anchor);
            end if;
            if Inside then
               Append (Out_Text, [1 .. S => ' '] & L (L'First + Sb .. L'Last));
               Changed := True;
            else
               Append (Out_Text, L);
            end if;
            if M < A'Last then
               Append (Out_Text, LF);
            end if;
            Was_At := Was_At + L'Length + 1;
         end;
      end loop;
      if Changed then
         Remember (B, Other);
         Change_Text (B, 0, Length (B), To_String (Out_Text));
         B.Cursor := Natural'Min (Cursor, Length (B));
         B.Anchor := Natural'Min (Anchor, Length (B));
         B.Joined_Next := True;
      end if;
   end Untab_Lists;

   function Is_Item (A : Line_Array; N : Positive) return Boolean is
      Kind   : Mark_Found;
      From   : Positive;
      Level  : Heading_Level;
      Indent : Natural;
   begin
      Marks_In (A, N, Kind, From, Level, Indent);
      return Kind in Bullet_Mark | Number_Mark;
   end Is_Item;

   --  The column L's text begins at (in bytes too, once Untab_Lists has
   --  made the list's tabs spaces).
   function Spaces (L : String) return Natural is (Column_After (L, Lead_Bytes (L)));

   function Item_Indent (A : Line_Array; N : Positive) return Natural is (Spaces (To_String (A (N))));

   --  Where the text of item N begins, counted from 0 at the line's start:
   --  after a heading's or an item's marks, as Bare takes them away; a
   --  quote's stay with the text, so another line's begins at 0.
   function Text_Column (A : Line_Array; N : Positive) return Natural is
      Kind   : Mark_Found;
      From   : Positive;
      Level  : Heading_Level;
      Indent : Natural;
   begin
      Marks_In (A, N, Kind, From, Level, Indent);
      return (if Kind in Heading_Mark | Bullet_Mark | Number_Mark then From - 1 else 0);
   end Text_Column;

   --  The last line of item N with what is under it: the lines after it
   --  that reach its text column (the blank lines between them too).
   function Block_End (A : Line_Array; N : Positive) return Positive is
      Column : constant Natural := Text_Column (A, N);
      Last   : Positive := N;
   begin
      for M in N + 1 .. A'Last loop
         declare
            L : constant String := To_String (A (M));
         begin
            if not Blank (L) then
               exit when Spaces (L) < Column;
               Last := M;
            end if;
         end;
      end loop;
      return Last;
   end Block_End;

   --  The item before N at N's depth in the same list, 0 for none.
   function Sibling_Before (A : Line_Array; N : Positive) return Natural is
      Indent : constant Natural := Item_Indent (A, N);
   begin
      for M in reverse A'First .. N - 1 loop
         declare
            L : constant String := To_String (A (M));
         begin
            if not Blank (L) then
               if Spaces (L) < Indent then
                  return 0;
               elsif Spaces (L) = Indent then
                  return (if Is_Item (A, M) then M else 0);
               end if;
            end if;
         end;
      end loop;
      return 0;
   end Sibling_Before;

   --  The item N is in, 0 for none.
   function Parent_Of (A : Line_Array; N : Positive) return Natural is
      Indent : constant Natural := Item_Indent (A, N);
   begin
      for M in reverse A'First .. N - 1 loop
         declare
            L : constant String := To_String (A (M));
         begin
            if not Blank (L) and then Spaces (L) < Indent then
               return (if Is_Item (A, M) then M else 0);
            end if;
         end;
      end loop;
      return 0;
   end Parent_Of;

   --  L with By more spaces before it, or -By fewer.
   function Shifted (L : String; By : Integer) return String is
   begin
      if Blank (L) or else By = 0 then
         return L;
      elsif By > 0 then
         return [1 .. By => ' '] & L;
      else
         return L (L'First + Natural'Min (-By, Spaces (L)) .. L'Last);
      end if;
   end Shifted;

   procedure Shift (A : in out Line_Array; First, Last : Positive; By : Integer) is
   begin
      for M in First .. Last loop
         A (M) := To_Unbounded_String (Shifted (To_String (A (M)), By));
      end loop;
   end Shift;

   --  The number an item at N's depth would have after its sibling: one
   --  more than a numbered sibling's, else 1.
   function Next_Number (A : Line_Array; Sibling : Natural) return Positive is
   begin
      if Sibling > 0 then
         declare
            L : constant String := To_String (A (Sibling));
            I : constant Positive := L'First + Spaces (L);
            J : Natural := I;
         begin
            while J <= L'Last and then L (J) in '0' .. '9' loop
               pragma Loop_Variant (Increases => J);
               J := J + 1;
            end loop;
            if J > I and then J - I <= 9 then
               return Natural'Value (L (I .. J - 1)) + 1;
            end if;
         end;
      end if;
      return 1;
   end Next_Number;

   function Image_Of (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      return S (S'First + 1 .. S'Last);
   end Image_Of;

   --  The whole text from A, the cursor on line Line, Column bytes into
   --  its text (as Text_Column counts), or at its text's start when
   --  Column is negative. With Select_Last > 0, lines Select_First ..
   --  Select_Last are selected instead, as a format over several lines
   --  leaves them.
   procedure Put_All (B : in out Buffer; A : Line_Array; Line : Positive; Column : Integer;
                      Select_First : Positive := 1; Select_Last : Natural := 0)
   is
      Joined : Unbounded_String;
      At_Pos : Natural := 0;
      From   : Natural := 0;
      To     : Natural := 0;
   begin
      for M in A'Range loop
         if M = Select_First then
            From := Length (Joined);
         end if;
         if M = Line then
            declare
               L          : constant String := To_String (A (M));
               Column_Max : constant Natural :=
                 L'Length - (if L'Length > 0 and then L (L'Last) = ASCII.CR then 1 else 0);
               Into       : Natural := Natural'Min (Column_Max, Text_Column (A, M) + Natural'Max (0, Column));
            begin
               --  Never inside a character.
               while Into > 0 and then Into < L'Length and then Is_Continuation (L (L'First + Into)) loop
                  pragma Loop_Variant (Decreases => Into);
                  Into := Into - 1;
               end loop;
               At_Pos := Length (Joined) + Into;
            end;
         end if;
         Append (Joined, A (M));
         if M = Select_Last then
            To := Length (Joined);
         end if;
         if M < A'Last then
            Append (Joined, LF);
         end if;
      end loop;
      if To_String (Joined) = To_String (B.Data) then
         return;
      end if;
      if Select_Last > 0 and then Select_Last > Select_First then
         Replace_Selecting (B, 0, Length (B), To_String (Joined), From + 1, To);
      else
         Replace_Selecting (B, 0, Length (B), To_String (Joined), At_Pos + 1, 0);
      end if;
   end Put_All;

   --  The cursor's line, and how far into its text it is.
   procedure Cursor_Place (B : Buffer; A : Line_Array; Line : out Positive; Column : out Integer) is
   begin
      Line := Line_Of (B, B.Cursor);
      Column := B.Cursor - Line_First (B, Line) - Text_Column (A, Line);
   end Cursor_Place;

   function Heading_Of (B : Buffer) return Heading_Level is
      N      : constant Positive := Line_Of (B, B.Cursor);
      Kind   : Mark_Found;
      From   : Positive;
      Level  : Heading_Level;
      Indent : Natural;
   begin
      Marks_In (Lines_Of (B, 1, N), N, Kind, From, Level, Indent);
      return (if Kind = Heading_Mark then Level else 0);
   end Heading_Of;

   function Can_Indent (B : Buffer) return Boolean is
      N : constant Positive := Line_Of (B, Selection_First (B));
      A : constant Line_Array := Lines_Of (B, 1, Line_Count (B));
   begin
      return Is_Item (A, N) and then Sibling_Before (A, N) > 0;
   end Can_Indent;

   function Can_Outdent (B : Buffer) return Boolean is
      N : constant Positive := Line_Of (B, Selection_First (B));
      A : constant Line_Array := Lines_Of (B, 1, Line_Count (B));
   begin
      return Is_Item (A, N) and then Item_Indent (A, N) > 0;
   end Can_Outdent;

   --  The touched lines from the first item among them, with what is under
   --  the last, moved By spaces (those indented at least as far as it).
   procedure Move_Items (B : in out Buffer; A : in out Line_Array; N, Last : Positive; By : Integer) is
      Indent : constant Natural := Item_Indent (A, N);
      Line   : Positive;
      Column : Integer;
      Upto   : Positive := Natural'Max (Last, Block_End (A, N));
   begin
      Cursor_Place (B, A, Line, Column);
      for M in N .. Last loop
         if Is_Item (A, M) then
            Upto := Positive'Max (Upto, Block_End (A, M));
         end if;
      end loop;
      for M in N .. Upto loop
         if Spaces (To_String (A (M))) >= Indent then
            A (M) := To_Unbounded_String (Shifted (To_String (A (M)), By));
         end if;
      end loop;
      Put_All (B, A, Line, Column, N, Last);
   end Move_Items;

   procedure Indent_Item_Spaced (B : in out Buffer) is
      F, L : Positive;
      A    : Line_Array := Lines_Of (B, 1, Line_Count (B));
   begin
      Touched (B, F, L);
      if not Is_Item (A, F) then
         return;
      end if;
      declare
         Sibling : constant Natural := Sibling_Before (A, F);
      begin
         if Sibling = 0 then
            return;
         end if;
         declare
            By    : constant Integer := Text_Column (A, Sibling) - Item_Indent (A, F);
            Nests : Boolean := True;   --  the first item of a list under the sibling
            Text  : constant String := To_String (A (F));
         begin
            for M in Sibling + 1 .. F - 1 loop
               if Is_Item (A, M) and then Item_Indent (A, M) = Text_Column (A, Sibling) then
                  Nests := False;
               end if;
            end loop;
            --  A numbered item that begins a list there is its 1.
            if Nests and then Text (Text'First + Spaces (Text)) in '0' .. '9' then
               declare
                  I : constant Positive := Text'First + Spaces (Text);
                  J : Positive := I;
               begin
                  while J <= Text'Last and then Text (J) in '0' .. '9' loop
                     pragma Loop_Variant (Increases => J);
                     J := J + 1;
                  end loop;
                  A (F) := To_Unbounded_String (Text (Text'First .. I - 1) & "1" & Text (J .. Text'Last));
               end;
            end if;
            Move_Items (B, A, F, L, By);
         end;
      end;
   end Indent_Item_Spaced;

   procedure Indent_Item (B : in out Buffer) is
   begin
      Untab_Lists (B);
      Indent_Item_Spaced (B);
      B.Joined_Next := False;
   end Indent_Item;

   procedure Outdent_Item_Spaced (B : in out Buffer) is
      F, L : Positive;
      A    : Line_Array := Lines_Of (B, 1, Line_Count (B));
   begin
      Touched (B, F, L);
      if not Is_Item (A, F) or else Item_Indent (A, F) = 0 then
         return;
      end if;
      declare
         Parent : constant Natural := Parent_Of (A, F);
         To     : constant Natural := (if Parent > 0 then Item_Indent (A, Parent) else 0);
      begin
         Move_Items (B, A, F, L, To - Item_Indent (A, F));
      end;
   end Outdent_Item_Spaced;

   procedure Outdent_Item (B : in out Buffer) is
   begin
      Untab_Lists (B);
      Outdent_Item_Spaced (B);
      B.Joined_Next := False;
   end Outdent_Item;

   procedure Make_List_Spaced (B : in out Buffer; Kind : List_Kind) is
      F, L   : Positive;
      A      : Line_Array := Lines_Of (B, 1, Line_Count (B));
      Line   : Positive;
      Column : Integer;
      Want   : constant Mark_Found := (if Kind = Bullets then Bullet_Mark else Number_Mark);
   begin
      Touched (B, F, L);
      Cursor_Place (B, A, Line, Column);
      for M in F .. L loop
         declare
            Old    : constant String := To_String (A (M));
            K      : Mark_Found;
            From   : Positive;
            Level  : Heading_Level;
            Indent : Natural;
         begin
            Marks_In (A, M, K, From, Level, Indent);
            if (not Blank (Old) or else F = L) and then K /= Want then
               declare
                  Item    : constant Boolean := K in Bullet_Mark | Number_Mark;
                  Lead    : constant String := [1 .. (if Item or else K = No_Mark then Indent else 0) => ' '];
                  Text    : constant String :=
                    (if K = No_Mark then Old (Old'First + Natural'Min (Indent, Old'Length) .. Old'Last)
                     elsif K = Quote_Mark then Old else Old (From .. Old'Last));
                  Marker  : constant String :=
                    (if Kind = Bullets then "- " else Image_Of (Next_Number (A, Sibling_Before (A, M))) & ". ");
                  Before  : constant Natural := Text_Column (A, M);
                  Under   : constant Positive := (if Item then Block_End (A, M) else M);
               begin
                  A (M) := To_Unbounded_String (Lead & Marker & Text);
                  --  What was under it keeps under it.
                  if Item and then Under > M then
                     Shift (A, M + 1, Under, Lead'Length + Marker'Length - Before);
                  end if;
               end;
            end if;
         end;
      end loop;
      Put_All (B, A, Line, Column, F, L);
   end Make_List_Spaced;

   procedure Make_List (B : in out Buffer; Kind : List_Kind) is
   begin
      Untab_Lists (B);
      Make_List_Spaced (B, Kind);
      B.Joined_Next := False;
   end Make_List;

   procedure Remove_List_Spaced (B : in out Buffer) is
      F, L   : Positive;
      A      : Line_Array := Lines_Of (B, 1, Line_Count (B));
      Line   : Positive;
      Column : Integer;
      Last   : Natural := 0;   --  the last line made a paragraph
      First  : Natural := 0;
   begin
      Touched (B, F, L);
      Cursor_Place (B, A, Line, Column);
      for M in F .. L loop
         if Is_Item (A, M) then
            declare
               Old    : constant String := To_String (A (M));
               Before : constant Natural := Text_Column (A, M);
               Under  : constant Positive := Block_End (A, M);
            begin
               A (M) := To_Unbounded_String (Old (Old'First + Before .. Old'Last));
               if Under > M then
                  Shift (A, M + 1, Under, -Before);
               end if;
               First := (if First = 0 then M else First);
               Last := M;
            end;
         end if;
      end loop;
      if First = 0 then
         return;
      end if;
      --  A paragraph of its own: blank lines around it, where there is text.
      declare
         Before : constant Boolean := First > A'First and then not Blank (To_String (A (First - 1)));
         After  : constant Boolean := Last < A'Last and then not Blank (To_String (A (Last + 1)));
         R      : Line_Array (1 .. A'Length + Boolean'Pos (Before) + Boolean'Pos (After));
         K      : Positive := 1;
         Moved  : Positive := Line;
      begin
         for M in A'Range loop
            if M = First and then Before then
               R (K) := Null_Unbounded_String;
               K := K + 1;
            end if;
            if M = Line then
               Moved := K;
            end if;
            R (K) := A (M);
            K := K + 1;
            if M = Last and then After then
               R (K) := Null_Unbounded_String;
               K := K + 1;
            end if;
         end loop;
         --  The touched lines where they are now: a blank line went in
         --  before First, and one after Last.
         Put_All (B, R, Moved, Column,
                  F + (if F >= First then Boolean'Pos (Before) else 0),
                  L + Boolean'Pos (Before) + (if L > Last then Boolean'Pos (After) else 0));
      end;
   end Remove_List_Spaced;

   procedure Remove_List (B : in out Buffer) is
   begin
      Untab_Lists (B);
      Remove_List_Spaced (B);
      B.Joined_Next := False;
   end Remove_List;

   procedure Set_Heading (B : in out Buffer; Level : Heading_Level) is
      F, L : Positive;
   begin
      Touched (B, F, L);
      declare
         Lines : Line_Array := Lines_Of (B, F, L);
         Marks : constant String (1 .. Natural (Level)) := [others => '#'];
      begin
         for N in Lines'Range loop
            declare
               Old : constant String := To_String (Lines (N));
            begin
               if not Blank (Old) or else F = L then
                  Lines (N) := To_Unbounded_String
                    ((if Level > 0 then Marks & " " else "") & Bare (Old));
               end if;
            end;
         end loop;
         Put_Lines (B, Lines, Keep_Selection => F /= L);
      end;
   end Set_Heading;

   procedure Toggle_List (B : in out Buffer; Kind : List_Kind) is
      F, L : Positive;
      A    : constant Line_Array := Lines_Of (B, 1, Line_Count (B));
      Want : constant Mark_Found := (if Kind = Bullets then Bullet_Mark else Number_Mark);
      Were : Boolean := True;
      Any  : Boolean := False;   --  a line with text: on none, a list is begun
   begin
      Touched (B, F, L);
      for M in F .. L loop
         if not Blank (To_String (A (M))) then
            declare
               K      : Mark_Found;
               From   : Positive;
               Level  : Heading_Level;
               Indent : Natural;
            begin
               Marks_In (A, M, K, From, Level, Indent);
               Any := True;
               Were := Were and then K = Want;
            end;
         end if;
      end loop;
      if Were and then Any then
         Remove_List (B);
      else
         Make_List (B, Kind);
      end if;
   end Toggle_List;

   function In_List (B : Buffer; Kind : List_Kind) return Boolean is
      N      : constant Positive := Line_Of (B, B.Cursor);
      K      : Mark_Found;
      From   : Positive;
      Level  : Heading_Level;
      Indent : Natural;
   begin
      Marks_In (Lines_Of (B, 1, N), N, K, From, Level, Indent);
      return K = (if Kind = Bullets then Bullet_Mark else Number_Mark);
   end In_List;

   procedure Toggle_Quote (B : in out Buffer) is
      F, L : Positive;
   begin
      Touched (B, F, L);
      declare
         Lines : Line_Array := Lines_Of (B, F, L);
         Were  : Boolean := True;
         Any   : Boolean := False;
      begin
         for N in Lines'Range loop
            if not Blank (To_String (Lines (N))) then
               Any := True;
               if Kind_Of (To_String (Lines (N))) /= Quote_Mark then
                  Were := False;
               end if;
            end if;
         end loop;
         Were := Were and then Any;
         for N in Lines'Range loop
            declare
               Old   : constant String := To_String (Lines (N));
               Kind  : Mark_Found;
               From  : Positive;
               Level : Heading_Level;
            begin
               Leading (Old, Kind, From, Level);
               if Were and then Kind = Quote_Mark then
                  Lines (N) := To_Unbounded_String (Old (From .. Old'Last));
               elsif not Were then
                  Lines (N) := To_Unbounded_String ((if Blank (Old) then ">" else "> ") & Old);
               end if;
            end;
         end loop;
         Put_Lines (B, Lines, Keep_Selection => F /= L);
      end;
   end Toggle_Quote;

   procedure Toggle_Code_Block (B : in out Buffer) is
      F, L : Positive;
   begin
      Touched (B, F, L);
      declare
         Lines : constant Line_Array := Lines_Of (B, F, L);
      begin
         if L > F and then Is_Fence (To_String (Lines (F))) and then Is_Fence (To_String (Lines (L))) then
            Put_Range (B, F, L, Lines (F + 1 .. L - 1), Keep_Selection => True);
         else
            declare
               Top    : constant Positive := F;
               Bottom : constant Positive := L;
               Fenced : Line_Array (Top .. Bottom + 2);
            begin
               Fenced (F) := To_Unbounded_String ("```");
               Fenced (F + 1 .. L + 1) := Lines;
               Fenced (L + 2) := To_Unbounded_String ("```");
               declare
                  Joined : Unbounded_String;
                  First  : constant Natural := Line_First (B, F);
                  Last   : constant Natural :=
                    (if L < Line_Count (B) then Line_First (B, L + 1) - 1 else Length (B));
               begin
                  for N in Fenced'Range loop
                     Append (Joined, Fenced (N));
                     if N < Fenced'Last then
                        Append (Joined, LF);
                     end if;
                  end loop;
                  --  The cursor inside, at the end of the code.
                  Replace_Selecting (B, First, Last, To_String (Joined), Length (Joined) - 3, 0);
               end;
            end;
         end if;
      end;
   end Toggle_Code_Block;

   --  The bytes the inline formats apply to: the selection without the
   --  spaces at its ends, or the word around the cursor.
   procedure Span_Of (B : Buffer; First, Last : out Natural) is
      S : constant String := To_String (B.Data);
   begin
      First := Selection_First (B);
      Last := Selection_Last (B);
      if First = Last then
         while First > 0 and then Is_Word (S (First)) loop
            pragma Loop_Variant (Decreases => First);
            First := First - 1;
         end loop;
         while Last < S'Length and then Is_Word (S (Last + 1)) loop
            pragma Loop_Variant (Increases => Last);
            Last := Last + 1;
         end loop;
      else
         while First < Last and then (Is_Space (S (First + 1)) or else S (First + 1) in ASCII.LF | ASCII.CR) loop
            pragma Loop_Variant (Increases => First);
            First := First + 1;
         end loop;
         while Last > First and then (Is_Space (S (Last)) or else S (Last) in ASCII.LF | ASCII.CR) loop
            pragma Loop_Variant (Decreases => Last);
            Last := Last - 1;
         end loop;
      end if;
   end Span_Of;

   Mark_Char : constant array (Inline_Kind) of Character := [Strong | Emphasis => '*', Code => '`'];

   --  How many of the mark's character run up to the span on each side.
   procedure Runs (B : Buffer; Kind : Inline_Kind; First, Last : Natural; Before, After : out Natural) is
      S  : constant String := To_String (B.Data);
      Ch : constant Character := Mark_Char (Kind);
   begin
      Before := 0;
      After := 0;
      while First - Before > 0 and then S (First - Before) = Ch loop
         pragma Loop_Variant (Increases => Before);
         Before := Before + 1;
      end loop;
      while Last + After < S'Length and then S (Last + After + 1) = Ch loop
         pragma Loop_Variant (Increases => After);
         After := After + 1;
      end loop;
   end Runs;

   function Has (Kind : Inline_Kind; Before, After : Natural) return Boolean
   is (case Kind is
          when Strong   => Before >= 2 and then After >= 2,
          when Emphasis => Before mod 2 = 1 and then After mod 2 = 1,
          when Code     => Before >= 1 and then After >= 1);

   --  Whether a run of N of the mark's character opens or closes Kind:
   --  ** does bold, * italic, *** both; a run of backticks, code.
   function Counts (Kind : Inline_Kind; N : Natural) return Boolean
   is (case Kind is
          when Strong   => N >= 2,
          when Emphasis => N mod 2 = 1,
          when Code     => N >= 1);

   --  The marks of Kind around First .. Last further off on their line (the
   --  cursor in the middle of a bold phrase): with the runs of the mark's
   --  character before First counted, Kind is open there, and Open_At is
   --  where the run that opened it ends; Close_At is where the next run
   --  after Last that closes it begins.
   procedure Enclosing (B : Buffer; Kind : Inline_Kind; First, Last : Natural; Found : out Boolean;
                        Open_At, Close_At : out Natural)
   is
      S          : constant String := To_String (B.Data);
      Ch         : constant Character := Mark_Char (Kind);
      Line_Start : constant Natural := Start_Of_Line (B, First);
      Line_End   : constant Natural := End_Of_Line (B, Last);
      Open       : Boolean := False;
      I          : Natural := Line_Start + 1;
   begin
      Found := False;
      Open_At := 0;
      Close_At := 0;
      while I <= First loop
         pragma Loop_Variant (Increases => I);
         if S (I) = Ch and then (I = 1 or else S (I - 1) /= '\') then
            declare
               J : Natural := I;
            begin
               while J < First and then S (J + 1) = Ch loop
                  pragma Loop_Variant (Increases => J);
                  J := J + 1;
               end loop;
               if Counts (Kind, J - I + 1) then
                  Open := not Open;
                  Open_At := J;   --  the run's last byte
               end if;
               I := J + 1;
            end;
         else
            I := I + 1;
         end if;
      end loop;
      if not Open then
         return;
      end if;
      I := Last + 1;
      while I <= Line_End loop
         pragma Loop_Variant (Increases => I);
         if S (I) = Ch and then S (I - 1) /= '\' then
            declare
               J : Natural := I;
            begin
               while J < Line_End and then S (J + 1) = Ch loop
                  pragma Loop_Variant (Increases => J);
                  J := J + 1;
               end loop;
               if Counts (Kind, J - I + 1) then
                  Close_At := I - 1;   --  before the run's first byte
                  Found := True;
                  return;
               end if;
               I := J + 1;
            end;
         else
            I := I + 1;
         end if;
      end loop;
   end Enclosing;

   function Inline_Mark (B : Buffer; Kind : Inline_Kind) return Boolean is
      First, Last, Before, After, Open_At, Close_At : Natural;
      Found : Boolean;
   begin
      Span_Of (B, First, Last);
      Runs (B, Kind, First, Last, Before, After);
      if Has (Kind, Before, After) then
         return True;
      end if;
      Enclosing (B, Kind, First, Last, Found, Open_At, Close_At);
      return Found;
   end Inline_Mark;

   function Open_Of (Kind : Tag_Kind) return String
   is (case Kind is when Highlight => "<mark>", when Underline => "<u>", when Strike => "<s>");
   function Close_Of (Kind : Tag_Kind) return String
   is (case Kind is when Highlight => "</mark>", when Underline => "</u>", when Strike => "</s>");

   --  The tags of Kind around First .. Last on their lines: an opening one
   --  before with no closing one between, and a closing one after with no
   --  opening one between. Open_At and Close_At are where they begin.
   procedure Around (B : Buffer; Kind : Tag_Kind; First, Last : Natural; Found : out Boolean;
                     Open_At, Close_At : out Natural)
   is
      S          : constant String := To_String (B.Data);
      O          : constant String := Open_Of (Kind);
      C          : constant String := Close_Of (Kind);
      Line_Start : constant Natural := Start_Of_Line (B, First);
      Line_End   : constant Natural := End_Of_Line (B, Last);
      Opened     : Boolean := False;
   begin
      Found := False;
      Open_At := 0;
      Close_At := 0;
      for Q in reverse Line_Start + 1 .. First loop   --  Q: a tag's last byte
         exit when Q - C'Length >= Line_Start and then S (Q - C'Length + 1 .. Q) = C;
         if Q - O'Length >= Line_Start and then S (Q - O'Length + 1 .. Q) = O then
            Open_At := Q - O'Length;
            Opened := True;
            exit;
         end if;
      end loop;
      if not Opened then
         return;
      end if;
      for Q in Last + 1 .. Line_End loop   --  Q: a tag's first byte
         exit when Q + O'Length - 1 <= Line_End and then S (Q .. Q + O'Length - 1) = O;
         if Q + C'Length - 1 <= Line_End and then S (Q .. Q + C'Length - 1) = C then
            Close_At := Q - 1;
            Found := True;
            return;
         end if;
      end loop;
   end Around;

   function Tag_Mark (B : Buffer; Kind : Tag_Kind) return Boolean is
      First, Last, Open_At, Close_At : Natural;
      Found                          : Boolean;
   begin
      Span_Of (B, First, Last);
      Around (B, Kind, First, Last, Found, Open_At, Close_At);
      return Found;
   end Tag_Mark;

   procedure Toggle_Tag (B : in out Buffer; Kind : Tag_Kind) is
      First, Last, Open_At, Close_At : Natural;
      Found   : Boolean;
      Word_At : constant Boolean := not Has_Selection (B);
      Was     : constant Natural := B.Cursor;
      O       : constant String := Open_Of (Kind);
      C       : constant String := Close_Of (Kind);
   begin
      Span_Of (B, First, Last);
      Around (B, Kind, First, Last, Found, Open_At, Close_At);
      if Found then
         --  The tags go; what they held stays selected, or the cursor in it.
         declare
            Inner : constant String := Slice (B.Data, Open_At + O'Length + 1, Close_At);
         begin
            Replace_Selecting (B, Open_At, Close_At + C'Length, Inner, 1, Inner'Length);
            if Word_At then
               B.Cursor := Natural'Max (Open_At, Was - O'Length);
               B.Anchor := B.Cursor;
            end if;
         end;
      elsif First = Last then
         Replace_Selecting (B, First, Last, O & C, O'Length + 1, 0);   --  type between them
      else
         declare
            Inner : constant String := Slice (B.Data, First + 1, Last);
         begin
            Replace_Selecting (B, First, Last, O & Inner & C, O'Length + 1, O'Length + Inner'Length);
            if Word_At then
               B.Cursor := Was + O'Length;
               B.Anchor := B.Cursor;
            end if;
         end;
      end if;
   end Toggle_Tag;

   procedure Toggle_Inline (B : in out Buffer; Kind : Inline_Kind) is
      First, Last, Before, After : Natural;
      --  The word at the cursor: formatted, and the cursor stays in it.
      Word_At : constant Boolean := not Has_Selection (B);
      Was     : constant Natural := B.Cursor;
      Width : constant Positive := (if Kind = Strong then 2 else 1);
      Mark  : constant String (1 .. Width) := [others => Mark_Char (Kind)];
   begin
      Span_Of (B, First, Last);
      Runs (B, Kind, First, Last, Before, After);
      if not Has (Kind, Before, After) then
         --  Inside a longer bold phrase: its marks go, from both its ends.
         declare
            Open_At, Close_At : Natural;
            Found             : Boolean;
         begin
            Enclosing (B, Kind, First, Last, Found, Open_At, Close_At);
            if Found then
               declare
                  Sel_From : constant Natural := Selection_First (B);
                  Sel_To   : constant Natural := Selection_Last (B);
                  Inner    : constant String := Slice (B.Data, Open_At + 1, Close_At);
               begin
                  --  Open_At - Width .. Open_At and Close_At .. Close_At + Width
                  --  are the marks taken away; the text between them stays.
                  Replace (B, Open_At - Width, Close_At + Width, Inner, Other);
                  B.Anchor := Sel_From - Width;
                  B.Cursor := Sel_To - Width;
                  if Word_At then
                     B.Cursor := Was - Width;
                     B.Anchor := B.Cursor;
                  end if;
               end;
               return;
            end if;
         end;
      end if;
      declare
         Inner : constant String := Slice (B.Data, First + 1, Last);
      begin
         if Has (Kind, Before, After) then
            --  Take the marks away from both sides; Inner stays selected.
            Replace_Selecting (B, First - Width, Last + Width, Inner, 1, Inner'Length);
            if Word_At then
               B.Cursor := Was - Width;
               B.Anchor := B.Cursor;
            end if;
         elsif First = Last then
            Replace_Selecting (B, First, Last, Mark & Mark, Width + 1, 0);   --  type between them
         else
            Replace_Selecting (B, First, Last, Mark & Inner & Mark, Width + 1, Width + Inner'Length);
            if Word_At then
               B.Cursor := Was + Width;
               B.Anchor := B.Cursor;
            end if;
         end if;
      end;
   end Toggle_Inline;

   function Written (Address : String) return String
   is (if (for some C of Address => C in ' ' | '(' | ')' | ASCII.HT) then "<" & Address & ">" else Address);

   --  Square brackets in a link's text would end it early.
   function Bracketed (S : String) return String is
      R : Unbounded_String;
   begin
      for C of S loop
         if C in '[' | ']' then
            Append (R, '\');
         end if;
         Append (R, C);
      end loop;
      return To_String (R);
   end Bracketed;

   procedure Insert_Reference (B : in out Buffer; Bang : String; Address : String; Otherwise : String) is
      First, Last : Natural;
   begin
      if Has_Selection (B) then
         Span_Of (B, First, Last);
      else
         First := B.Cursor;
         Last := B.Cursor;
      end if;
      declare
         Inner : constant String := (if First < Last then Slice (B.Data, First + 1, Last) else Otherwise);
         S     : constant String := Bang & "[" & Bracketed (Inner) & "](" & Written (Address) & ")";
      begin
         Replace_Selecting (B, First, Last, S, S'Length + 1, 0);
      end;
   end Insert_Reference;

   procedure Insert_Link (B : in out Buffer; Address : String) is
   begin
      Insert_Reference (B, "", Address, Address);
   end Insert_Link;

   procedure Insert_Picture (B : in out Buffer; Address : String) is
      --  The file's name, without its folders or its ending.
      From : Positive := Address'First;
      Upto : Natural := Address'Last;
   begin
      for K in Address'Range loop
         if Address (K) in '/' | '\' then
            From := K + 1;
         end if;
      end loop;
      for K in reverse From .. Address'Last loop
         if Address (K) = '.' then
            Upto := K - 1;
            exit;
         end if;
      end loop;
      Insert_Reference (B, "!", Address, (if Upto >= From then Address (From .. Upto) else "picture"));
   end Insert_Picture;

   procedure Insert_Rule (B : in out Buffer) is
      --  A blank line on each side: under a paragraph's line, "---" would
      --  make that line a heading.
      S      : constant String := To_String (B.Data);
      At_Pos : constant Natural := Selection_Last (B);
      Start  : constant Natural := Start_Of_Line (B, At_Pos);
      Before : constant String :=
        (if At_Pos > Start then LF & LF
         elsif At_Pos > 0 and then not (At_Pos >= 2 and then S (At_Pos - 1) = LF) then "" & LF
         else "");
      After  : constant String :=
        (if At_Pos < S'Length and then S (At_Pos + 1) /= LF then LF & LF
         elsif At_Pos < S'Length then "" & LF
         else "" & LF);
      Ins    : constant String := Before & "---" & After;
   begin
      Replace_Selecting (B, At_Pos, At_Pos, Ins, Ins'Length + 1, 0);
   end Insert_Rule;

   -------------------------------------------------------- on the page

   function Line_Text_Of (B : Buffer; N : Positive) return String
   is (Slice (B.Data, Line_First (B, N) + 1, Line_Last (B, N)));

   function Current_Line (B : Buffer) return String
   is (Slice (B.Data, Start_Of_Line (B, B.Cursor) + 1, End_Of_Line (B, B.Cursor)));

   function In_Code_Block (B : Buffer) return Boolean is
      Fences : Natural := 0;
      Here   : constant Positive := Line_Of (B, B.Cursor);
   begin
      for N in 1 .. Here - 1 loop
         if Is_Fence (Slice (B.Data, Line_First (B, N) + 1, Line_Last (B, N))) then
            Fences := Fences + 1;
         end if;
      end loop;
      return Fences mod 2 = 1;
   end In_Code_Block;

   procedure Page_Enter_Spaced (B : in out Buffer) is
   begin
      if Has_Selection (B) then
         Replace (B, Selection_First (B), Selection_Last (B), "", Other);
      end if;
      if In_Code_Block (B) then
         declare
            Here : constant Positive := Line_Of (B, B.Cursor);
            Line : constant String := Slice (B.Data, Line_First (B, Here) + 1, Line_Last (B, Here));
         begin
            if Blank (Line) and then Here < Line_Count (B)
              and then Is_Fence (Slice (B.Data, Line_First (B, Here + 1) + 1, Line_Last (B, Here + 1)))
            then
               --  Enter on an empty line at the code's end: out of it, to a
               --  new paragraph after it.
               declare
                  Fence_End : constant Natural :=
                    (if Here + 1 < Line_Count (B) then Line_First (B, Here + 2) - 1 else Length (B));
                  Fence     : constant String := Slice (B.Data, Line_First (B, Here + 1) + 1, Fence_End);
               begin
                  Replace_Selecting (B, Line_First (B, Here), Fence_End, Fence & LF & LF,
                                     Fence'Length + 3, 0);
               end;
            else
               Insert (B, "" & LF);
            end if;
         end;
         return;
      end if;
      --  At the end of what the line shows, with only marks after it
      --  (the ** closing a bold word): the break goes after them.
      declare
         Rest : constant String := Slice (B.Data, B.Cursor + 1, End_Of_Line (B, B.Cursor));
         I    : Positive := Rest'First;
         Only : Boolean := Rest'Length > 0;
      begin
         --  Closing marks and closing tags (</mark>) only.
         while Only and then I <= Rest'Last loop
            pragma Loop_Variant (Increases => I);
            if Rest (I) in '*' | '_' | '`' then
               I := I + 1;
            else
               Only := False;
               for K in Tag_Kind loop
                  declare
                     C : constant String := Close_Of (K);
                  begin
                     if I + C'Length - 1 <= Rest'Last and then Rest (I .. I + C'Length - 1) = C then
                        I := I + C'Length;
                        Only := True;
                        exit;
                     end if;
                  end;
               end loop;
            end if;
         end loop;
         if Only then
            Go (B, End_Of_Line (B, B.Cursor), False);
         end if;
      end;
      declare
         L      : constant String := Current_Line (B);
         Start  : constant Natural := Start_Of_Line (B, B.Cursor);
         Kind   : Mark_Found;
         From   : Positive;
         Level  : Heading_Level;
         Indent : Natural;
      begin
         Marks_In (Lines_Of (B, 1, Line_Of (B, B.Cursor)), Line_Of (B, B.Cursor), Kind, From, Level, Indent);
         From := L'First + From - 1;   --  Marks_In counts from 1, L from where it is in the text
         case Kind is
            when Bullet_Mark | Number_Mark | Quote_Mark =>
               if Kind /= Quote_Mark and then Blank (L (From .. L'Last)) and then Indent > 0 then
                  --  An empty item in a nested list: up a level, as in a
                  --  word processor.
                  Outdent_Item (B);
               elsif Blank (L (From .. L'Last)) then
                  --  An empty item ends the list (an empty quoted line, the
                  --  quote), with a blank line after it: text right under
                  --  an item would go on in the item.
                  declare
                     From_Here : Natural := Start;
                  begin
                     --  A quote's empty line before this one goes too.
                     if Kind = Quote_Mark and then Start >= 2 then
                        declare
                           Prev_Start : constant Natural := Start_Of_Line (B, Start - 1);
                           Prev       : constant String := Slice (B.Data, Prev_Start + 1, Start - 1);
                        begin
                           if Kind_Of (Prev) = Quote_Mark and then Blank (Prev (Prev'First + 1 .. Prev'Last)) then
                              From_Here := Prev_Start;
                           end if;
                        end;
                     end if;
                     Replace_Selecting (B, From_Here, Start + L'Length, "" & LF, 2, 0);
                  end;
               elsif Kind = Bullet_Mark then
                  Insert (B, LF & L (L'First .. From - 1));
               elsif Kind = Quote_Mark then
                  Insert (B, LF & ">" & LF & "> ");
               else
                  declare
                     Digits_End : Positive := L'First;
                  begin
                     while L (Digits_End) not in '0' .. '9' loop
                        pragma Loop_Variant (Increases => Digits_End);
                        Digits_End := Digits_End + 1;
                     end loop;
                     declare
                        First_Digit : constant Positive := Digits_End;
                     begin
                        while L (Digits_End) in '0' .. '9' loop
                           pragma Loop_Variant (Increases => Digits_End);
                           Digits_End := Digits_End + 1;
                        end loop;
                        declare
                           Next  : constant Natural := Natural'Value (L (First_Digit .. Digits_End - 1)) + 1;
                           Image : constant String := Natural'Image (Next);
                        begin
                           Insert (B, LF & L (L'First .. First_Digit - 1) & Image (2 .. Image'Last)
                                   & L (Digits_End) & " ");
                        end;
                     end;
                  end;
               end if;
            when others =>
               --  A heading's or a paragraph's end: a new paragraph.
               Replace (B, Selection_First (B), Selection_Last (B), LF & LF, Other);
         end case;
      end;
   end Page_Enter_Spaced;

   procedure Page_Enter (B : in out Buffer) is
   begin
      Untab_Lists (B);
      Page_Enter_Spaced (B);
      B.Joined_Next := False;
   end Page_Enter;

   function At_Block_Start (B : Buffer) return Boolean is
      Start  : constant Natural := Start_Of_Line (B, B.Cursor);
      Kind   : Mark_Found;
      From   : Positive;
      Level  : Heading_Level;
      Indent : Natural;
   begin
      if B.Cursor = Start then
         return True;
      end if;
      Marks_In (Lines_Of (B, 1, Line_Of (B, B.Cursor)), Line_Of (B, B.Cursor), Kind, From, Level, Indent);
      return Kind /= No_Mark and then B.Cursor - Start = From - 1;   --  From counts from 1
   end At_Block_Start;

   procedure Join_Back (B : in out Buffer) is
      Start : constant Natural := Start_Of_Line (B, B.Cursor);
      S     : constant String := To_String (B.Data);
      Q     : Natural := B.Cursor;
   begin
      if B.Cursor > Start and then Can_Outdent (B) then
         --  At a nested item's text: up a level, as in a word processor.
         Outdent_Item (B);
         return;
      elsif B.Cursor > Start then
         --  Its marks go: a heading or an item becomes a paragraph, apart
         --  from the text above it (under an item, it would go on in it).
         declare
            Above : constant Boolean :=
              Start > 0 and then Start >= 2 and then S (Start - 1) /= LF
              and then not Blank (Slice (B.Data, Start_Of_Line (B, Start - 1) + 1, Start - 1));
         begin
            Replace (B, Start, B.Cursor, (if Above then "" & LF else ""), Other);
         end;
         return;
      end if;
      --  Up over the line feeds and blank lines to the text before.
      while Q > 0 and then S (Q) in ASCII.LF | ASCII.CR | ' ' | ASCII.HT loop
         pragma Loop_Variant (Decreases => Q);
         Q := Q - 1;
      end loop;
      if Q < B.Cursor then
         Replace (B, Q, B.Cursor, "", Other);
      end if;
   end Join_Back;

   procedure Leave_Last_Block (B : in out Buffer) is
      Last_Line : constant String := Line_Text_Of (B, Line_Count (B));
   begin
      if Is_Fence (Last_Line) or else In_Code_Block (B) then
         Go (B, Length (B), False);
         Replace (B, Length (B), Length (B), LF & LF, Other);
      end if;
   end Leave_Last_Block;

   function At_Line_End (B : Buffer) return Boolean is (B.Cursor = End_Of_Line (B, B.Cursor));

   procedure Join_Forward (B : in out Buffer) is
      S : constant String := To_String (B.Data);
      Q : Natural := B.Cursor;
   begin
      while Q < S'Length and then S (Q + 1) in ASCII.LF | ASCII.CR | ' ' | ASCII.HT loop
         pragma Loop_Variant (Increases => Q);
         Q := Q + 1;
      end loop;
      if Q = B.Cursor then
         return;
      end if;
      --  And the next block's marks.
      declare
         Rest  : constant String := S (Q + 1 .. End_Of_Line (B, Q));
         Kind  : Mark_Found;
         From  : Positive;
         Level : Heading_Level;
      begin
         if Rest'Length > 0 then
            Leading (Rest, Kind, From, Level);
            if Kind /= No_Mark then
               Q := Q + (From - Rest'First);
            end if;
         end if;
      end;
      Replace_Selecting (B, B.Cursor, Q, "", 1, 0);
   end Join_Forward;

   procedure Remove (B : in out Buffer; First, Last : Natural) is
   begin
      if First < Last and then Last <= Length (B) then
         Replace (B, First, Last, "", Other);
      end if;
   end Remove;

end Scriptor.Buffers;
