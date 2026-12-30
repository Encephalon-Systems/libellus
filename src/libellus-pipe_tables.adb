package body Libellus.Pipe_Tables with SPARK_Mode is

   function Row_Start (S : String; First : Positive; Last : Natural) return Positive is
      I : Positive := First;
   begin
      while I <= Last and then (S (I) = ' ' or else S (I) = ASCII.HT) loop
         pragma Loop_Invariant (I in First .. Last);
         pragma Loop_Variant (Increases => I);
         I := I + 1;
      end loop;
      if I <= Last and then S (I) = '|' then
         I := I + 1;
         while I <= Last and then Is_Table_Space (S (I)) loop
            pragma Loop_Invariant (I in First + 1 .. Last);
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
      end if;
      return I;
   end Row_Start;

   procedure Next_Cell
     (S          : String;
      Last       : Natural;
      I          : in out Positive;
      Cell_First : out Positive;
      Cell_Last  : out Natural;
      Found      : out Boolean)
   is
      J : Positive := I;
   begin
      Cell_First := I;
      Cell_Last := I - 1;
      Found := False;
      if I > Last then
         return;
      end if;
      --  The cell: up to a pipe that no backslash comes before.
      while J <= Last and then S (J) /= '|' loop
         pragma Loop_Invariant (J in I .. Last);
         pragma Loop_Variant (Increases => J);
         if S (J) = '\' and then J < Last and then S (J + 1) = '|' then
            J := J + 2;
         else
            J := J + 1;
         end if;
      end loop;
      pragma Assert (J in I .. Last + 1);
      Cell_Last := J - 1;
      --  Trimmed.
      while Cell_First <= Cell_Last and then Is_Table_Space (S (Cell_First)) loop
         pragma Loop_Invariant (Cell_First in I .. Cell_Last);
         pragma Loop_Variant (Increases => Cell_First);
         Cell_First := Cell_First + 1;
      end loop;
      while Cell_Last >= Cell_First and then Is_Table_Space (S (Cell_Last)) loop
         pragma Loop_Invariant (Cell_Last in Cell_First .. J - 1);
         pragma Loop_Variant (Decreases => Cell_Last);
         Cell_Last := Cell_Last - 1;
      end loop;
      pragma Assert (Cell_Last < J);
      --  The pipe that ends it, and the spaces after the pipe.
      if J <= Last then
         J := J + 1;
         while J <= Last and then Is_Table_Space (S (J)) loop
            pragma Loop_Invariant (J in I + 1 .. Last and then Cell_Last < J);
            pragma Loop_Variant (Increases => J);
            J := J + 1;
         end loop;
      end if;
      pragma Assert (Cell_Last < J and then J > I and then J <= Last + 1);
      I := J;
      Found := True;
   end Next_Cell;

   function Cell_Count (S : String; First : Positive; Last : Natural) return Natural is
      I     : Positive := Row_Start (S, First, Last);
      N     : Natural := 0;
      CF    : Positive;
      CL    : Natural;
      Found : Boolean;
   begin
      while I <= Last loop
         pragma Loop_Invariant (I >= S'First and then N <= I - First);
         pragma Loop_Variant (Increases => I);
         Next_Cell (S, Last, I, CF, CL, Found);
         exit when not Found;
         N := N + 1;
      end loop;
      return N;
   end Cell_Count;

   function Is_Delimiter_Row (S : String; First : Positive; Last : Natural) return Boolean is
      P : Positive := First;

      --  Past the spaces at P.
      procedure Skip_Spaces
      with Pre  => P >= First and then First >= S'First and then Last <= S'Last and then S'Last < Positive'Last,
           Post => P >= P'Old and then P <= Natural'Max (Last + 1, P'Old)
      is
      begin
         while P <= Last and then Is_Table_Space (S (P)) loop
            pragma Loop_Invariant (P >= P'Loop_Entry and then P <= Last);
            pragma Loop_Variant (Increases => P);
            P := P + 1;
         end loop;
      end Skip_Spaces;

   begin
      while P <= Last and then (S (P) = ' ' or else S (P) = ASCII.HT) loop
         pragma Loop_Invariant (P in First .. Last);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      if P <= Last and then S (P) = '|' then
         P := P + 1;
      end if;
      --  Markers, each spaces, maybe a colon, hyphens, maybe a colon,
      --  spaces, parted by pipes; maybe a pipe after the last.
      --  Each marker takes a character at least, so as many rounds as
      --  there are characters are enough.
      for Round in First .. Last loop
         pragma Loop_Invariant (P >= First);
         exit when P > Last;
         Skip_Spaces;
         if P <= Last and then S (P) = ':' then
            P := P + 1;
         end if;
         if P > Last or else S (P) /= '-' then
            return False;
         end if;
         P := P + 1;   --  the first hyphen
         while P <= Last and then S (P) = '-' loop
            pragma Loop_Invariant (P >= First and then P <= Last);
            pragma Loop_Variant (Increases => P);
            P := P + 1;
         end loop;
         if P <= Last and then S (P) = ':' then
            P := P + 1;
         end if;
         Skip_Spaces;
         if P > Last then
            return True;
         elsif S (P) /= '|' then
            return False;
         end if;
         P := P + 1;
         Skip_Spaces;
         if P > Last then
            return True;   --  a trailing pipe
         end if;
      end loop;
      return False;   --  nothing but spaces and a pipe
   end Is_Delimiter_Row;

end Libellus.Pipe_Tables;
