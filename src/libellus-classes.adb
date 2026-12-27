package body Libellus.Classes with SPARK_Mode is

   function In_Table (T : Unicode_Tables.Range_Table; C : Code_Point) return Boolean is
      Lo : Natural;
      Hi : Natural;
   begin
      if T'Length = 0 then
         return False;
      end if;
      Lo := T'First;
      Hi := T'Last;
      while Lo <= Hi loop
         pragma Loop_Invariant (Lo in T'Range and then Hi <= T'Last);
         pragma Loop_Variant (Decreases => Hi - Lo);
         declare
            Mid : constant Positive := Lo + (Hi - Lo) / 2;
         begin
            if C < T (Mid).First then
               exit when Mid = T'First;
               Hi := Mid - 1;
            elsif C > T (Mid).Last then
               exit when Mid = T'Last;
               Lo := Mid + 1;
            else
               return True;
            end if;
         end;
      end loop;
      return False;
   end In_Table;

end Libellus.Classes;
