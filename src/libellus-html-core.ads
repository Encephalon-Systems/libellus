with Libellus.Inlines;
--  The renderer. Private: only Libellus.HTML (always with Pass_Raw_HTML
--  False) and the conformance tests use it.
private package Libellus.HTML.Core with SPARK_Mode is

   procedure Render (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer;
                     Pass_Raw_HTML : Boolean)
   with Pre  => Into.Last <= Into.Capacity and then Blocks.Valid (D) and then Blocks.">=" (D.Count, 1)
                 and then Source'Last < Positive'Last
                 and then C.Max_Text <= Blocks.Max_Source + 16,
        Post => Into.Last <= Into.Capacity;

end Libellus.HTML.Core;
