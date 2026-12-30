--  The rows of a pipe table (GitHub Flavored Markdown, its tables
--  extension), read as cmark-gfm reads them: a row is cells parted by
--  pipes, a leading and a trailing pipe optional; a pipe after a backslash
--  is not a parting but part of the cell, which then holds a plain pipe
--  (in a code span too). A table's second row, the delimiter row, is cells
--  of hyphens with a colon on either side or both: their alignment.
--
--  A row is never copied or allocated: each function walks the source.
package Libellus.Pipe_Tables with SPARK_Mode, Pure is

   type Alignment is (None, Left, Center, Right);

   --  The characters cmark-gfm trims from a cell and skips after a pipe.
   function Is_Table_Space (Ch : Character) return Boolean
   is (Ch in ' ' | ASCII.HT | ASCII.VT | ASCII.FF);

   --  Where the first cell of the row S (First .. Last) starts: past the
   --  spaces before it, and one leading pipe and the spaces after it.
   function Row_Start (S : String; First : Positive; Last : Natural) return Positive
   with Pre  => First in S'Range and then Last <= S'Last and then S'Last < Positive'Last,
        Post => Row_Start'Result in First .. Natural'Max (Last, First - 1) + 1;

   --  The cell that starts at I (Row_Start, or where the last one left
   --  off), trimmed: S (Cell_First .. Cell_Last), maybe empty. I moves
   --  past it and the pipe that ends it. Found is False, and nothing
   --  moves, when I is past Last: the row has no more cells.
   procedure Next_Cell
     (S          : String;
      Last       : Natural;
      I          : in out Positive;
      Cell_First : out Positive;
      Cell_Last  : out Natural;
      Found      : out Boolean)
   with Pre  => Last <= S'Last and then S'Last < Positive'Last and then I >= S'First,
        Post => (if Found
                 then I > I'Old and then I <= Last + 1
                      and then Cell_First >= I'Old and then Cell_Last < I
                      and then Cell_Last >= Cell_First - 1
                 else I = I'Old and then I > Last);

   --  How many cells the row S (First .. Last) has: 0 when it is not a row.
   function Cell_Count (S : String; First : Positive; Last : Natural) return Natural
   with Pre => First in S'Range and then Last <= S'Last and then S'Last < Positive'Last;

   --  Whether S (First .. Last) is a delimiter row.
   function Is_Delimiter_Row (S : String; First : Positive; Last : Natural) return Boolean
   with Pre => First in S'Range and then Last <= S'Last and then S'Last < Positive'Last;

   --  The alignment the cell S (First .. Last) of a delimiter row gives.
   function Align_Of (S : String; First : Positive; Last : Natural) return Alignment
   is (if Last < First or else First not in S'Range or else Last not in S'Range then None
       elsif S (First) = ':' and then S (Last) = ':' and then Last > First then Center
       elsif S (First) = ':' then Left
       elsif S (Last) = ':' then Right
       else None)
   with Pre => Last <= S'Last;

end Libellus.Pipe_Tables;
