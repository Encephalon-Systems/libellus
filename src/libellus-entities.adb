with Libellus.Entity_Table; use Libellus.Entity_Table;

package body Libellus.Entities with SPARK_Mode is

   --  Name against the table's name of E: -1, 0 or 1. A row whose bounds
   --  are not in Names (none is) compares as greater, which is still safe.
   function Compare (Name : String; E : Entity) return Integer is
   begin
      if E.First not in Names'Range or else E.Last not in Names'Range or else E.First > E.Last then
         return -1;
      end if;
      declare
         Key : String renames Names (E.First .. E.Last);
      begin
         if Name < Key then
            return -1;
         elsif Name > Key then
            return 1;
         else
            return 0;
         end if;
      end;
   end Compare;

   procedure Lookup (Name : String; One, Two : out Code_Point; Found : out Boolean) is
      Lo : Positive := Table'First;
      Hi : Natural := Table'Last;
   begin
      One := 0;
      Two := 0;
      Found := False;
      if Name'Length = 0 or else Name'Length > Longest_Name then
         return;
      end if;
      while Lo <= Hi loop
         pragma Loop_Invariant (Lo in Table'Range and then Hi <= Table'Last);
         pragma Loop_Invariant (One = 0 and then Two = 0 and then not Found);
         pragma Loop_Variant (Decreases => Hi - Lo);
         declare
            Mid : constant Positive := Lo + (Hi - Lo) / 2;
            R   : constant Integer := Compare (Name, Table (Mid));
         begin
            if R < 0 then
               exit when Mid = Table'First;
               Hi := Mid - 1;
            elsif R > 0 then
               exit when Mid = Table'Last;
               Lo := Mid + 1;
            else
               One := Table (Mid).One;
               Two := Table (Mid).Two;
               Found := One /= 0;
               if not Found then
                  Two := 0;
               end if;
               return;
            end if;
         end;
      end loop;
   end Lookup;

end Libellus.Entities;
