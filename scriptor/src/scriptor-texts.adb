with Ada.Unchecked_Deallocation;

package body Scriptor.Texts with SPARK_Mode is

   procedure Free is new Ada.Unchecked_Deallocation (String, Bytes);

   function Slice (T : Text; First : Positive; Last : Natural) return String is
   begin
      if Last < First then
         return "";
      end if;
      --  Built where the result goes (the secondary stack), not on the
      --  stack: a slice may be the whole of a long document.
      return R : String (1 .. Last - First + 1) do
         R := T.Data (First .. Last);
      end return;
   end Slice;

   function To_String (T : Text) return String is (Slice (T, 1, T.Used));


   procedure Replace (T : in out Text; First, Last : Natural; S : String) is
      Old_Used : constant Natural := T.Used;
      New_Used : constant Natural := Old_Used - (Last - First) + S'Length;
   begin
      if T.Data /= null and then T.Data'Last >= New_Used then
         --  In place: the tail moves (Ada copies overlapping slices whole).
         T.Data (First + S'Length + 1 .. New_Used) := T.Data (Last + 1 .. Old_Used);
         T.Data (First + 1 .. First + S'Length) := S;
         T.Used := New_Used;
      else
         declare
            Room     : constant Positive :=
              Positive'Max (Positive'Max (New_Used, 64),
                            (if New_Used <= Max_Length / 2 then 2 * New_Used else Max_Length));
            pragma Warnings (Off, "could be declared constant");   --  SPARK moves it: a variable
            New_Data : Bytes := new String'(1 .. Room => ' ');
            pragma Warnings (On, "could be declared constant");
         begin
            if T.Data /= null then
               New_Data (1 .. First) := T.Data (1 .. First);
               New_Data (First + S'Length + 1 .. New_Used) := T.Data (Last + 1 .. Old_Used);
            end if;
            New_Data (First + 1 .. First + S'Length) := S;
            Free (T.Data);
            T.Data := New_Data;
            T.Used := New_Used;
         end;
      end if;
   end Replace;

   procedure Set (T : in out Text; S : String) is
   begin
      Replace (T, 0, T.Used, S);
   end Set;

   procedure Clear (T : in out Text) is
   begin
      Free (T.Data);
      T.Used := 0;
   end Clear;

   function Equal (A, B : Text) return Boolean is (To_String (A) = To_String (B));

end Scriptor.Texts;
