--  The parts of links that both the block and the inline parser read
--  (spec 4.7 and 6.3): link labels, destinations and titles, and whole link
--  reference definitions. Each works on S (I .. Last); "Ok" or a length of
--  0 says there was none, and then I is unchanged.
package Libellus.Link_Syntax with SPARK_Mode, Pure is

   Max_Label : constant := 999;

   --  What every reader here needs: I at most one past Last, Last within
   --  S, and S ending short of Positive'Last so that I + 2 cannot overflow.
   function Fits (S : String; I : Positive; Last : Natural) return Boolean
   is (S'Last < Positive'Last - 2 and then I >= S'First and then Last <= S'Last and then I <= Last + 1);

   --  Spaces and tabs, at most one line feed, spaces and tabs.
   procedure Skip_Spaces_Newline (S : String; I : in out Positive; Last : Natural)
   with Pre  => Fits (S, I, Last),
        Post => I in I'Old .. Last + 1;

   --  A link destination: its range without any angle brackets.
   procedure Destination (S : String; I : in out Positive; Last : Natural; First_D : out Positive;
                          Last_D : out Natural; Ok : out Boolean)
   with Pre  => Fits (S, I, Last),
        Post => I in I'Old .. Last + 1
                and then (if Ok then First_D in I'Old .. Last + 1 and then Last_D in First_D - 1 .. Last
                          else I = I'Old);

   --  A link title in quotes or parentheses: its range without them.
   procedure Title (S : String; I : in out Positive; Last : Natural; First_T : out Positive; Last_T : out Natural;
                    Ok : out Boolean)
   with Pre  => Fits (S, I, Last),
        Post => I in I'Old .. Last + 1
                and then (if Ok then First_T in I'Old + 1 .. Last and then Last_T in First_T - 1 .. Last
                                     and then I > I'Old
                          else I = I'Old);

   --  A link label at S (I) ('['): its length with the brackets, or 0.
   function Label_Length (S : String; I : Positive; Last : Natural) return Natural
   with Pre  => Fits (S, I, Last),
        Post => Label_Length'Result = 0
                or else (Label_Length'Result in 2 .. Max_Label + 2 and then Label_Length'Result <= Last - I + 1);

   type Definition is record
      Label_First, Dest_First, Title_First : Positive := 1;   --  the label without its brackets
      Label_Last, Dest_Last, Title_Last    : Natural := 0;
      Has_Title                            : Boolean := False;
      Next                                 : Positive := 1;   --  where the text after it starts
   end record;

   --  A link reference definition at S (First), which starts a line;
   --  Ok is false when none starts there. Every range it gives is in
   --  S (First .. Last), and Next is past First.
   procedure Read_Definition (S : String; First : Positive; Last : Natural; D : out Definition; Ok : out Boolean)
   with Pre  => Fits (S, First, Last),
        Post => (if Ok then D.Next in First + 1 .. Last + 1
                            and then D.Label_First >= First and then D.Label_Last <= Last
                            and then D.Dest_First >= First and then D.Dest_Last <= Last
                            and then D.Title_First >= First and then D.Title_Last <= Last);

end Libellus.Link_Syntax;
