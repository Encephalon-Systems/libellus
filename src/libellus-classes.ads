--  The character classes of the CommonMark spec (section 2.1).
with Libellus.Unicode_Tables;

package Libellus.Classes with SPARK_Mode, Pure is

   --  ! " # $ % & ' ( ) * + , - . / : ; < = > ? @ [ \ ] ^ _ ` { | } ~
   function Is_ASCII_Punctuation (Ch : Character) return Boolean
   is (Ch in '!' .. '/' | ':' .. '@' | '[' .. '`' | '{' .. '~');

   --  A space or a tab (the spec's "space or tab").
   function Is_Space_Or_Tab (Ch : Character) return Boolean is (Ch = ' ' or else Ch = ASCII.HT);

   --  A line ending: line feed or carriage return.
   function Is_Line_Ending (Ch : Character) return Boolean is (Ch = ASCII.LF or else Ch = ASCII.CR);

   function Is_ASCII_Digit (Ch : Character) return Boolean is (Ch in '0' .. '9');

   function Is_ASCII_Letter (Ch : Character) return Boolean is (Ch in 'a' .. 'z' | 'A' .. 'Z');

   function Is_ASCII_Alphanumeric (Ch : Character) return Boolean
   is (Is_ASCII_Digit (Ch) or else Is_ASCII_Letter (Ch));

   --  Whether C lies in one of T's ranges. T must be sorted and disjoint
   --  for the answer to be right; any table is searched safely.
   function In_Table (T : Unicode_Tables.Range_Table; C : Code_Point) return Boolean;

   --  Unicode whitespace: Zs, or tab, line feed, form feed, carriage return.
   function Is_Unicode_Whitespace (C : Code_Point) return Boolean
   is (C in 9 | 10 | 12 | 13 or else In_Table (Unicode_Tables.Space_Separator, C));

   --  Unicode punctuation: general category P or S (the spec, 0.31).
   function Is_Unicode_Punctuation (C : Code_Point) return Boolean
   is (In_Table (Unicode_Tables.Punctuation, C));

end Libellus.Classes;
