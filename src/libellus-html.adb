with Libellus.HTML.Core;

package body Libellus.HTML with SPARK_Mode is

   procedure Render (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer) is
   begin
      Core.Render (Source, D, C, Into, Pass_Raw_HTML => False);
   end Render;

end Libellus.HTML;
