--  A .mdeb book (libellus/docs/mdeb.md) opened as a book: its chapters in
--  reading order (contents.md when it has one, else the sorted walk of
--  book/), the metadata as the title page, the place the reader left
--  and their bookmarks, and the contents panel that shows them.
--
--  A place is a chapter and a sheet of it (0 the first); places are kept
--  in Scriptor's settings under the book's Identifier, so moving the book
--  to another folder or drive keeps them.
--
--  Not in SPARK: it is files, folders and drawing.

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Fenestra.Geometry;     use Fenestra.Geometry;
with Tabula.Canvases;       use Tabula.Canvases;
with Tabula.Widgets;        use Tabula.Widgets;

package Scriptor.Books is

   type Entry_Kind is (Chapter_Entry, Heading_Entry, Bookmark_Entry);

   type Book_Entry is record
      Kind  : Entry_Kind := Chapter_Entry;
      Title : Unbounded_String;
      Path  : Unbounded_String;   --  the chapter's file, in full; "" for a heading
      Depth : Natural := 0;       --  how far in, in the contents
      Sheet : Natural := 0;       --  a bookmark's sheet of its chapter
   end record;

   package Entry_Vectors is new Ada.Containers.Vectors (Positive, Book_Entry);

   type Book is record
      Root       : Unbounded_String;   --  the book's folder, in full; "" for no book
      Title      : Unbounded_String;
      Identifier : Unbounded_String;
      Entries    : Entry_Vectors.Vector;   --  the contents: chapters and headings, in order
      Marks      : Entry_Vectors.Vector;   --  the bookmarks, in the order they were set
      Cursor     : Natural := 0;           --  the panel's chosen row, 0 for none
      Top        : Positive := 1;          --  the panel's first row in view
   end record;

   --  The book Path is in or is (a folder holding metadata.md and book/,
   --  whose metadata says Format mdeb), in full; "" when it is in none.
   function Root_Of (Path : String) return String;

   --  Read the book at Root (from Root_Of). The title page (metadata.md)
   --  comes first, then the chapters.
   procedure Open (B : out Book; Root : String);

   function Is_Open (B : Book) return Boolean is (Length (B.Root) > 0);

   --  The entry of the chapter at Path, 0 when it is not one of the book's.
   function Chapter_Index (B : Book; Path : String) return Natural;

   --  The chapter By chapters on from entry From (headings are passed
   --  over), 0 when there is none that far.
   function Step_Chapter (B : Book; From : Natural; By : Integer) return Natural;

   --  The first chapter after the title page, or the title page.
   function Opening_Chapter (B : Book) return Natural;

   --  The place the reader left: a chapter's path and sheet; Path is ""
   --  when none is kept or its chapter is gone.
   procedure Remember (B : Book; Path : String; Sheet : Natural);
   procedure Recall (B : Book; Path : out Unbounded_String; Sheet : out Natural);

   --  Set a bookmark at Path's Sheet, or take it away when there is one.
   procedure Toggle_Mark (B : in out Book; Path : String; Sheet : Natural; Added : out Boolean);
   function Is_Marked (B : Book; Path : String; Sheet : Natural) return Boolean;

   --  The contents panel: the entries, then (when there are bookmarks) a
   --  heading and the bookmarks.
   function Rows (B : Book) return Natural;
   function Row (B : Book; I : Positive) return Book_Entry with Pre => I <= Rows (B);
   procedure Move (B : in out Book; By : Integer);
   procedure Draw (B : in out Book; S : in out Style; C : in out Canvas; Area : Rect;
                   Shown : String; Focused : Boolean)
   with Pre => Valid (Area);
   function Row_At (B : Book; S : Style; Area : Rect; X, Y : Coord) return Natural;

   --  "12_the-road.md" as a title: "The road".
   function Fallback_Title (Name : String) return String;

end Scriptor.Books;
