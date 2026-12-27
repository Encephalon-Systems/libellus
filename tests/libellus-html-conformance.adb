with Libellus.HTML.Core;

package body Libellus.HTML.Conformance is

   procedure Render_As_Spec (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer) is
   begin
      Core.Render (Source, D, C, Into, Pass_Raw_HTML => True);
   end Render_As_Spec;

end Libellus.HTML.Conformance;
