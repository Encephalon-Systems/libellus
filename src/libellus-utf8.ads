--  UTF-8, one code point at a time. Every malformed sequence (a stray
--  continuation byte, a truncated or overlong sequence, a surrogate, a value
--  past U+10FFFF) reads as U+FFFD and one byte, so reading always advances.
package Libellus.UTF8 with SPARK_Mode, Pure is

   --  The code point that starts at S (I), and its length in bytes.
   procedure Decode (S : String; I : Positive; C : out Code_Point; Length : out Positive)
   with Pre  => I in S'Range,
        Post => Length in 1 .. 4 and then Length <= S'Last - I + 1;

   --  Where the code point that ends just before S (I) starts: I - 1, or up
   --  to three bytes further back over continuation bytes, never before
   --  S'First.
   function Previous_Start (S : String; I : Positive) return Positive
   with Pre  => S'Last < Positive'Last and then I > S'First and then I - 1 <= S'Last,
        Post => Previous_Start'Result in S'First .. I - 1 and then Previous_Start'Result >= I - 4;

   --  The number of bytes C takes in UTF-8.
   function Encoded_Length (C : Code_Point) return Positive
   is (if C < 16#80# then 1 elsif C < 16#800# then 2 elsif C < 16#1_0000# then 3 else 4)
   with Post => Encoded_Length'Result in 1 .. 4;

   --  C in UTF-8, in S (First .. First + Encoded_Length (C) - 1).
   procedure Encode (C : Code_Point; S : in out String; First : Positive)
   with Pre => First in S'Range and then Encoded_Length (C) <= S'Last - First + 1;

end Libellus.UTF8;
