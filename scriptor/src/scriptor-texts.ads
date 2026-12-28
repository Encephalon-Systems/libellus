--  A text being edited: bytes, held on the heap and grown as needed, so a
--  document of any length up to Max_Length can be edited in place. The
--  editor's buffer and its undo log keep their bytes here. Proved: every
--  operation says what it does to the bytes, and none can index outside
--  them or overflow.
package Scriptor.Texts with SPARK_Mode is
   pragma Unevaluated_Use_Of_Old (Allow);   --  the old text, read inside quantifiers

   Max_Length : constant := 2 ** 30;   --  a gigabyte

   type Text is limited private
   with Default_Initial_Condition => Length (Text) = 0;

   function Length (T : Text) return Natural
   with Post => Length'Result <= Max_Length;

   function Element (T : Text; I : Positive) return Character
   with Pre => I <= Length (T);

   --  Bytes First .. Last, as a String from 1.
   function Slice (T : Text; First : Positive; Last : Natural) return String
   with Pre  => Last <= Length (T) and then First <= Last + 1,
        Post => Slice'Result'First = 1 and then Slice'Result'Length = Last - First + 1
                and then (for all I in Slice'Result'Range => Slice'Result (I) = Element (T, First + I - 1));

   function To_String (T : Text) return String
   with Post => To_String'Result'First = 1 and then To_String'Result'Length = Length (T)
                and then (for all I in To_String'Result'Range => To_String'Result (I) = Element (T, I));

   --  Bytes First + 1 .. Last become S: positions as the editor counts
   --  them, 0 before the first byte.
   procedure Replace (T : in out Text; First, Last : Natural; S : String)
   with Pre  => First <= Last and then Last <= Length (T)
                and then S'Length <= Max_Length - (Length (T) - (Last - First)),
        Post => Length (T) = Length (T)'Old - (Last - First) + S'Length
                and then (for all I in 1 .. First => Element (T, I) = To_String (T)'Old (I))
                and then (for all I in 1 .. S'Length => Element (T, First + I) = S (S'First - 1 + I))
                and then (for all I in First + S'Length + 1 .. Length (T) =>
                            Element (T, I) = To_String (T)'Old (I - S'Length + (Last - First)));

   procedure Set (T : in out Text; S : String)
   with Pre  => S'Length <= Max_Length,
        Post => Length (T) = S'Length
                and then (for all I in 1 .. S'Length => Element (T, I) = S (S'First - 1 + I));

   --  Empty, its memory given back.
   procedure Clear (T : in out Text)
   with Post => Length (T) = 0;

   function Equal (A, B : Text) return Boolean
   with Post => Equal'Result = (To_String (A) = To_String (B));

private

   type Bytes is access String;

   type Text is limited record
      Data : Bytes := null;     --  null while empty and never grown
      Used : Natural := 0;
   end record
   with Type_Invariant => Text.Used <= Max_Length
                          and then (if Text.Data = null then Text.Used = 0
                                    else Text.Data'First = 1 and then Text.Used <= Text.Data'Last);

   function Length (T : Text) return Natural is (T.Used);
   function Element (T : Text; I : Positive) return Character is (T.Data (I));

end Scriptor.Texts;
