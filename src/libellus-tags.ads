--  HTML tags as the spec defines them (section 6.6), for HTML blocks
--  (section 4.6) and raw HTML inlines: recognised so the rest of a document
--  parses as the spec says. Libellus never runs or passes them on; the
--  renderer escapes them.
package Libellus.Tags with SPARK_Mode, Pure is

   --  S (I .. Last) begins with Prefix, ignoring ASCII case.
   function Starts_With (S : String; I : Positive; Last : Natural; Prefix : String) return Boolean
   with Pre  => I in S'Range and then Last <= S'Last and then Prefix'Length <= 64,
        Post => (if Starts_With'Result and then Prefix'Length > 0
                 then Last >= I and then Last - I + 1 >= Prefix'Length);

   --  Where an open tag that starts at S (I), with '<', ends: the index of
   --  its '>', or 0 when S (I .. Last) does not start with one.
   function Open_Tag (S : String; I : Positive; Last : Natural) return Natural
   with Pre  => I in S'Range and then Last <= S'Last,
        Post => Open_Tag'Result = 0 or else Open_Tag'Result in I + 1 .. Last;

   --  Likewise a closing tag ("</name>").
   function Closing_Tag (S : String; I : Positive; Last : Natural) return Natural
   with Pre  => I in S'Range and then Last <= S'Last,
        Post => Closing_Tag'Result = 0 or else Closing_Tag'Result in I + 1 .. Last;

   --  The start condition (1 .. 7) of an HTML block whose line, from its
   --  first non-space character, is S (I .. Last); 0 for none. Condition 7
   --  cannot interrupt a paragraph, so it is only reported when Can_Seven.
   function Block_Start (S : String; I : Positive; Last : Natural; Can_Seven : Boolean) return Natural
   with Pre  => I in S'Range and then Last <= S'Last,
        Post => Block_Start'Result <= 7;

   --  Whether S (I .. Last) holds the end condition of an HTML block of
   --  start condition Kind 1 .. 5 (6 and 7 end at a blank line).
   function Block_Ends (S : String; I : Positive; Last : Natural; Kind : Natural) return Boolean
   with Pre => I in S'Range and then Last <= S'Last;

end Libellus.Tags;
