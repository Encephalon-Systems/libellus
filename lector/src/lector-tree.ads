--  The sidebar: the Markdown documents under a folder, as a tree. A folder
--  has a button that opens it below itself, its entries indented, and
--  closes it again; a folder is read only when it is opened. Hidden
--  entries (a name that begins with '.') are left out.
with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Fenestra.Geometry;    use Fenestra.Geometry;
with Tabula.Canvases;      use Tabula.Canvases;
with Tabula.Widgets;       use Tabula.Widgets;

package Lector.Tree is

   type Row_Kind is (Parent_Row, Folder_Row, File_Row);

   type Row (Length : Natural) is record
      Kind  : Row_Kind;
      Depth : Natural := 0;           --  how far in
      Open  : Boolean := False;       --  a folder's: its entries follow
      Empty : Boolean := False;       --  a folder found to hold nothing to show
      Path  : String (1 .. Length);   --  in full
      Title : Unbounded_String;       --  what is shown: the title, else the name
   end record;

   package Row_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, Row);

   --  What a document or folder is called, for showing: a Markdown file's
   --  first heading; a folder's metadata.md Title (a .mdeb book or part);
   --  else its name.
   function Title_Of (Path : String) return String;

   --  At most this many entries of one folder are listed: a folder of a
   --  million files would otherwise hold the window up.
   Most : constant := 2_000;

   type Files is record
      Rows   : Row_Vectors.Vector;    --  the rows shown, top to bottom
      Folder : Row_Vectors.Vector;    --  one row: the folder at the top
      Cursor : Natural := 0;          --  the chosen row, 0 for none
      Top    : Positive := 1;         --  the first row in view
   end record;

   --  List Folder: its entries, with a row to go up from it. Open_Too (a
   --  folder under it, in full) is opened on the way down, with every
   --  folder between, so that one can go up and still see where one was.
   procedure Load (F : in out Files; Folder : String; Open_Too : String := "");

   function Folder_Of (F : Files) return String;

   --  Open a closed folder's row, close an open one.
   procedure Toggle (F : in out Files; I : Positive);

   --  The row whose Path is that, made the cursor and opened down to if
   --  it is under the folder; nothing if it is not there.
   procedure Reveal (F : in out Files; Path : String);

   --  Move the cursor; Left goes to a row's folder, or closes an open one.
   procedure Move (F : in out Files; By : Integer);
   procedure Left (F : in out Files);

   --  Draw the rows into Area, the cursor kept in view; Shown is the path
   --  of the document on screen, marked. Focused: the keyboard is here.
   procedure Draw (F : in out Files; S : in out Style; C : in out Canvas; Area : Rect;
                   Shown : String; Focused : Boolean)
   with Pre => Valid (Area);

   --  The row drawn at X, Y by the last Draw into Area, 0 for none.
   function Row_At (F : Files; S : Style; Area : Rect; X, Y : Coord) return Natural;

   function Row_Height (S : Style) return Positive;

   --  Whether a file name is a Markdown document's: ".md" or ".markdown",
   --  in any case.
   function Is_Markdown (Name : String) return Boolean;

end Lector.Tree;
