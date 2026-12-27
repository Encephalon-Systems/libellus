--  The parts of links that both the block and the inline parser read
--  (spec 4.7 and 6.3): link labels, destinations and titles, and whole link
--  reference definitions. Each works on S (I .. Last); "Ok" or a length of
--  0 says there was none, and then I is unchanged.
package Libellus.Link_Syntax with SPARK_Mode, Pure is

   Max_Label : constant := 999;

   --  Spaces and tabs, at most one line feed, spaces and tabs.
   procedure Skip_Spaces_Newline (S : String; I : in out Positive; Last : Natural)
   with Pre => Last <= S'Last;

   --  A link destination: its range without any angle brackets.
   procedure Destination (S : String; I : in out Positive; Last : Natural; First_D : out Positive;
                          Last_D : out Natural; Ok : out Boolean)
   with Pre => Last <= S'Last;

   --  A link title in quotes or parentheses: its range without them.
   procedure Title (S : String; I : in out Positive; Last : Natural; First_T : out Positive; Last_T : out Natural;
                    Ok : out Boolean)
   with Pre => Last <= S'Last;

   --  A link label at S (I) ('['): its length with the brackets, or 0.
   function Label_Length (S : String; I : Positive; Last : Natural) return Natural
   with Pre => Last <= S'Last;

   type Definition is record
      Label_First, Dest_First, Title_First : Positive := 1;   --  the label without its brackets
      Label_Last, Dest_Last, Title_Last    : Natural := 0;
      Has_Title                            : Boolean := False;
      Next                                 : Positive := 1;   --  where the text after it starts
   end record;

   --  A link reference definition at S (First), which starts a line;
   --  Ok is false when none starts there.
   procedure Read_Definition (S : String; First : Positive; Last : Natural; D : out Definition; Ok : out Boolean)
   with Pre => Last <= S'Last;

end Libellus.Link_Syntax;
