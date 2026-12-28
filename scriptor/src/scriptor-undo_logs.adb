package body Scriptor.Undo_Logs with SPARK_Mode is

   procedure Clear (L : in out Log) is
   begin
      Clear (L.Pool);
      L.Change_Count := 0;
      L.Count := 0;
      L.Now := 0;
   end Clear;

   --  The pool's bytes up to the end of change C (0 for none).
   function Pool_End (L : Log; C : Natural) return Natural
   with Pre => Valid (L), Post => Pool_End'Result <= Length (L.Pool);

   function Pool_End (L : Log; C : Natural) return Natural is
   begin
      if C = 0 or else C > L.Change_Count then
         return 0;
      end if;
      declare
         Ch : constant Change := L.Changes (C);
      begin
         if Ch.At_Pool <= Length (L.Pool) and then Ch.Removed <= Length (L.Pool) - Ch.At_Pool
           and then Ch.Inserted <= Length (L.Pool) - Ch.At_Pool - Ch.Removed
         then
            return Ch.At_Pool + Ch.Removed + Ch.Inserted;
         end if;
         return Length (L.Pool);
      end;
   end Pool_End;

   --  The changes of step S: First .. Last (Last < First for none).
   procedure Changes_Of (L : Log; S : Positive; First, Last : out Natural)
   with Pre  => Valid (L) and then S <= L.Count,
        Post => Last <= L.Change_Count and then First >= 1
   is
   begin
      First := Natural'Max (1, L.Steps (S).First_Change);
      Last := (if S < L.Count then L.Steps (S + 1).First_Change - 1 else L.Change_Count);
      Last := Natural'Min (Last, L.Change_Count);
   end Changes_Of;

   --  The oldest Drop steps forgotten, with their changes and bytes.
   procedure Forget_Oldest (L : in out Log; Drop : Positive)
   with Pre  => Valid (L) and then Drop < L.Count and then Drop <= L.Now,
        Post => Valid (L) and then L.Count = L.Count'Old - Drop
   is
      Cut   : constant Natural := Natural'Min (L.Steps (Drop + 1).First_Change - 1, L.Change_Count);
      Bytes : constant Natural :=
        (if Cut < L.Change_Count then Natural'Min (L.Changes (Cut + 1).At_Pool, Length (L.Pool))
         else Length (L.Pool));
   begin
      Replace (L.Pool, 0, Bytes, "");
      for C in 1 .. L.Change_Count - Cut loop
         pragma Loop_Invariant (Valid (L) and then L.Count = L.Count'Loop_Entry
                                and then L.Change_Count = L.Change_Count'Loop_Entry);
         L.Changes (C) := L.Changes (C + Cut);
         L.Changes (C).At_Pool := (if L.Changes (C).At_Pool >= Bytes then L.Changes (C).At_Pool - Bytes else 0);
      end loop;
      L.Change_Count := L.Change_Count - Cut;
      for S in 1 .. L.Count - Drop loop
         pragma Loop_Invariant (Valid (L) and then L.Count = L.Count'Loop_Entry and then L.Now = L.Now'Loop_Entry);
         L.Steps (S) := L.Steps (S + Drop);
         L.Steps (S).First_Change :=
           (if L.Steps (S).First_Change > Cut then L.Steps (S).First_Change - Cut else 1);
      end loop;
      L.Count := L.Count - Drop;
      L.Now := L.Now - Drop;
   end Forget_Oldest;

   procedure Start_Step (L : in out Log; Before : Mark) is
   begin
      --  What could be redone is gone.
      if L.Now < L.Count then
         L.Change_Count := Natural'Min (L.Change_Count, Natural'Max (1, L.Steps (L.Now + 1).First_Change) - 1);
         declare
            Keep : constant Natural := Pool_End (L, L.Change_Count);
         begin
            Replace (L.Pool, Keep, Length (L.Pool), "");
         end;
         L.Count := L.Now;
      end if;
      --  Too long: the oldest quarter goes (so the bytes are not moved at
      --  every step), the last kept. Too many: the oldest goes.
      if L.Count > Least_Steps
        and then (Length (L.Pool) > Most_Bytes or else L.Change_Count > Most_Changes - Most_Changes / 8)
      then
         Forget_Oldest (L, Positive'Max (1, Natural'Min (L.Count / 4, L.Count - Least_Steps)));
      elsif L.Count >= Most_Steps then
         Forget_Oldest (L, L.Count - Most_Steps + 1);
      end if;
      if L.Count = Most_Steps then   --  only if Least_Steps were Most_Steps
         Clear (L.Pool);
         L.Change_Count := 0;
         L.Count := 0;
         L.Now := 0;
      end if;
      L.Count := L.Count + 1;
      L.Now := L.Count;
      L.Steps (L.Count) := (First_Change => L.Change_Count + 1, Before => Before, After => Before);
   end Start_Step;

   procedure Record_Change (L : in out Log; First : Natural; Removed, Inserted : String) is
   begin
      if L.Count = 0 or else L.Now /= L.Count then
         return;   --  no step to record it in: nothing to undo
      end if;
      if Length (L.Pool) > Max_Length - Removed'Length - Inserted'Length then
         Clear (L);   --  past a gigabyte of changes: the history goes
         return;
      end if;
      --  Typing on: the same step's last change grows.
      if Removed'Length = 0 and then L.Change_Count >= Natural'Max (1, L.Steps (L.Count).First_Change) then
         declare
            Last : constant Positive := L.Change_Count;
            C    : constant Change := L.Changes (Last);
         begin
            if C.First <= Natural'Last - C.Inserted and then C.First + C.Inserted = First
              and then Pool_End (L, Last) = Length (L.Pool)
              and then C.Inserted <= Natural'Last - Inserted'Length
            then
               Replace (L.Pool, Length (L.Pool), Length (L.Pool), Inserted);
               L.Changes (Last).Inserted := C.Inserted + Inserted'Length;
               return;
            end if;
         end;
      end if;
      if L.Change_Count = Most_Changes then
         Clear (L);   --  one step of more changes than the log holds
         return;
      end if;
      declare
         At_Pool : constant Natural := Length (L.Pool);
      begin
         Replace (L.Pool, At_Pool, At_Pool, Removed);
         Replace (L.Pool, Length (L.Pool), Length (L.Pool), Inserted);
         L.Change_Count := L.Change_Count + 1;
         L.Changes (L.Change_Count) :=
           (First => First, At_Pool => At_Pool, Removed => Removed'Length, Inserted => Inserted'Length);
      end;
   end Record_Change;

   --  Change C undone in T (Forward: done again).
   procedure Apply (L : Log; T : in out Text; C : Positive; Forward : Boolean)
   with Pre => Valid (L) and then C <= L.Change_Count
   is
      Ch : constant Change := L.Changes (C);
   begin
      if Ch.At_Pool > Length (L.Pool) or else Ch.Removed > Length (L.Pool) - Ch.At_Pool
        or else Ch.Inserted > Length (L.Pool) - Ch.At_Pool - Ch.Removed
      then
         return;
      end if;
      declare
         Was : constant Natural := (if Forward then Ch.Removed else Ch.Inserted);   --  in T now
         Put : constant String :=
           (if Forward then Slice (L.Pool, Ch.At_Pool + Ch.Removed + 1, Ch.At_Pool + Ch.Removed + Ch.Inserted)
            else Slice (L.Pool, Ch.At_Pool + 1, Ch.At_Pool + Ch.Removed));
      begin
         if Ch.First <= Length (T) and then Was <= Length (T) - Ch.First
           and then Put'Length <= Max_Length - (Length (T) - Was)
         then
            Replace (T, Ch.First, Ch.First + Was, Put);
         end if;
      end;
   end Apply;

   procedure Undo (L : in out Log; T : in out Text; Here : Mark; Back_To : out Mark) is
      First, Last : Natural;
   begin
      Changes_Of (L, L.Now, First, Last);
      for C in reverse First .. Last loop
         Apply (L, T, C, Forward => False);
      end loop;
      L.Steps (L.Now).After := Here;
      Back_To := L.Steps (L.Now).Before;
      L.Now := L.Now - 1;
   end Undo;

   procedure Redo (L : in out Log; T : in out Text; Here : Mark; Forward_To : out Mark) is
      First, Last : Natural;
   begin
      L.Now := L.Now + 1;
      Changes_Of (L, L.Now, First, Last);
      for C in First .. Last loop
         Apply (L, T, C, Forward => True);
      end loop;
      L.Steps (L.Now).Before := Here;
      Forward_To := L.Steps (L.Now).After;
   end Redo;

end Scriptor.Undo_Logs;
