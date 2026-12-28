--  A document as HTML. Always safe: raw HTML in the document is written as
--  text (escaped), never as markup, and nothing in the output runs.
with Libellus.Blocks;
with Libellus.Inlines;

package Libellus.HTML with SPARK_Mode is

   --  Output goes into a fixed buffer; when it fills, Overflow is set and
   --  the rest is left out.
   type Buffer (Capacity : Natural) is record
      Text     : String (1 .. Capacity) := [others => ' '];
      Last     : Natural := 0;
      Overflow : Boolean := False;
   end record;

   function Output (B : Buffer) return String is (B.Text (1 .. B.Last))
   with Pre => B.Last <= B.Capacity;

   --  D, read from Source by Blocks.Parse, as HTML appended to Into.
   procedure Render (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer)
   with Pre  => Into.Last <= Into.Capacity and then Blocks.Valid (D) and then Blocks.">=" (D.Count, 1)
                 and then Source'Last < Positive'Last
                 and then C.Max_Text <= Blocks.Max_Source + 16,
        Post => Into.Last <= Into.Capacity;

end Libellus.HTML;
