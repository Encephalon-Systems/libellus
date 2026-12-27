--  Libellus ("little book"): a CommonMark reader in SPARK. See README.md.
package Libellus with SPARK_Mode, Pure is

   --  A Unicode scalar value or, in the tables, a code point.
   type Code_Point is range 0 .. 16#10F_FFF#;

   --  What an invalid UTF-8 sequence or a forbidden reference reads as.
   Replacement : constant Code_Point := 16#FFFD#;

end Libellus;
