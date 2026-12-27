--  For the spec's examples only: the renderer with raw HTML passed through
--  as the spec's expected output has it. Not part of the library (it lives
--  in tests/); no program built from src/ can reach it.
with Libellus.Blocks;
with Libellus.Inlines;

package Libellus.HTML.Conformance is

   procedure Render_As_Spec (Source : String; D : Blocks.Document; C : Inlines.Content; Into : in out Buffer);

end Libellus.HTML.Conformance;
