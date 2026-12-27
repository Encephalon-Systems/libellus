--  Named character references (the spec's section 2.5), the HTML5 list.
package Libellus.Entities with SPARK_Mode, Pure is

   --  The code points of the entity called Name (without '&' and ';'), and
   --  whether there is one. Two is 0 for an entity of one code point.
   procedure Lookup (Name : String; One, Two : out Code_Point; Found : out Boolean)
   with Post => (if not Found then One = 0 and then Two = 0);

   --  The longest entity name, so a scan need not look further.
   Longest_Name : constant := 32;

end Libellus.Entities;
