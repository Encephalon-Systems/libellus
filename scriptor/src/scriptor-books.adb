with Ada.Characters.Handling; use Ada.Characters.Handling;
with Ada.Containers.Generic_Array_Sort;
with Ada.Directories;         use Ada.Directories;
with Ada.Strings.Fixed;       use Ada.Strings.Fixed;
with Ada.Text_IO;
with Lector.Tree;
with Scriptor.Recovery;
with Tabula.Texts;

package body Scriptor.Books is

   Most_Entries : constant := 5_000;   --  a book larger than this shows its first entries

   ----------------------------------------------------------------- reading

   --  The file's lines, the first Most of them; none when it cannot be read.
   package Line_Vectors is new Ada.Containers.Vectors (Positive, Unbounded_String);

   function Lines_Of (Name : String; Most : Positive := 10_000) return Line_Vectors.Vector is
      F   : Ada.Text_IO.File_Type;
      Out_L : Line_Vectors.Vector;
   begin
      if not Exists (Name) or else Kind (Name) /= Ordinary_File then
         return Out_L;
      end if;
      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Name);
      while not Ada.Text_IO.End_Of_File (F) and then Natural (Out_L.Length) < Most loop
         declare
            L : constant String := Ada.Text_IO.Get_Line (F);
         begin
            --  A CRLF file's lines end in CR.
            Out_L.Append (To_Unbounded_String
              (if L'Length > 0 and then L (L'Last) = ASCII.CR then L (L'First .. L'Last - 1) else L));
         end;
      end loop;
      Ada.Text_IO.Close (F);
      return Out_L;
   exception
      when others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         return Out_L;
   end Lines_Of;

   --  A metadata table's value for Field (matched without case), "" when none.
   function Field_Of (Metadata_File, Field : String) return String is
   begin
      for L of Lines_Of (Metadata_File, 200) loop
         declare
            S    : constant String := Trim (To_String (L), Ada.Strings.Both);
            Bar2 : Natural;
         begin
            if S'Length > 2 and then S (S'First) = '|' then
               Bar2 := Index (S (S'First + 1 .. S'Last), "|");
               if Bar2 > 0
                 and then To_Lower (Trim (S (S'First + 1 .. Bar2 - 1), Ada.Strings.Both)) = To_Lower (Field)
               then
                  declare
                     Rest : constant String := S (Bar2 + 1 .. S'Last);
                     Bar3 : Natural := Rest'Last + 1;
                  begin
                     --  The cell ends at the next pipe that is not written \|.
                     for K in Rest'Range loop
                        if Rest (K) = '|' and then (K = Rest'First or else Rest (K - 1) /= '\') then
                           Bar3 := K;
                           exit;
                        end if;
                     end loop;
                     return Trim (Rest (Rest'First .. Bar3 - 1), Ada.Strings.Both);
                  end;
               end if;
            end if;
         end;
      end loop;
      return "";
   end Field_Of;

   function Fallback_Title (Name : String) return String is
      Base  : constant String :=
        (if Name'Length > 3 and then To_Lower (Name (Name'Last - 2 .. Name'Last)) = ".md"
         then Name (Name'First .. Name'Last - 3) else Name);
      From  : Positive := Base'First;
      Out_S : Unbounded_String;
   begin
      --  The number that gives the place, and the _ after it.
      while From <= Base'Last and then Is_Digit (Base (From)) loop
         From := From + 1;
      end loop;
      if From > Base'First and then From <= Base'Last and then Base (From) = '_' then
         From := From + 1;
      else
         From := Base'First;
      end if;
      for K in From .. Base'Last loop
         Append (Out_S, (if Base (K) in '-' | '_' then ' ' else Base (K)));
      end loop;
      declare
         S : String := To_String (Out_S);
      begin
         if S'Length > 0 then
            S (S'First) := To_Upper (S (S'First));
         end if;
         return (if S = "" then Name else S);
      end;
   end Fallback_Title;

   --  A chapter's title: its first heading, else what its name says.
   function Title_Of (File : String) return String is
   begin
      for L of Lines_Of (File, 60) loop
         declare
            S : constant String := Trim (To_String (L), Ada.Strings.Left);
            K : Natural := S'First;
         begin
            while K <= S'Last and then S (K) = '#' loop
               K := K + 1;
            end loop;
            if K > S'First and then K - S'First <= 6 and then K <= S'Last and then S (K) = ' ' then
               declare
                  T : constant String := Trim (S (K + 1 .. S'Last), Ada.Strings.Both);
               begin
                  if T /= "" then
                     return T;
                  end if;
               end;
            end if;
         end;
      end loop;
      return Fallback_Title (Simple_Name (File));
   end Title_Of;

   --  Section 3 of the spec: runs of digits by their value (a shorter run
   --  of the same value first), other characters without case, then exactly.
   function Before (A, B : String) return Boolean is
      I : Positive := A'First;
      J : Positive := B'First;
   begin
      while I <= A'Last and then J <= B'Last loop
         if Is_Digit (A (I)) and then Is_Digit (B (J)) then
            declare
               I2 : Positive := I;
               J2 : Positive := J;
            begin
               while I2 <= A'Last and then Is_Digit (A (I2)) loop
                  I2 := I2 + 1;
               end loop;
               while J2 <= B'Last and then Is_Digit (B (J2)) loop
                  J2 := J2 + 1;
               end loop;
               declare
                  DA : constant String := Trim (A (I .. I2 - 1), Ada.Strings.Left);
                  DB : constant String := Trim (B (J .. J2 - 1), Ada.Strings.Left);
                  --  Leading zeros off, to compare values of any length.
                  function Strip (D : String) return String is
                     K : Positive := D'First;
                  begin
                     while K < D'Last and then D (K) = '0' loop
                        K := K + 1;
                     end loop;
                     return D (K .. D'Last);
                  end Strip;
                  VA : constant String := Strip (DA);
                  VB : constant String := Strip (DB);
               begin
                  if VA'Length /= VB'Length then
                     return VA'Length < VB'Length;
                  elsif VA /= VB then
                     return VA < VB;
                  elsif DA'Length /= DB'Length then
                     return DA'Length < DB'Length;
                  end if;
               end;
               I := I2;
               J := J2;
            end;
         else
            declare
               CA : constant Character := To_Lower (A (I));
               CB : constant Character := To_Lower (B (J));
            begin
               if CA /= CB then
                  return CA < CB;
               end if;
            end;
            I := I + 1;
            J := J + 1;
         end if;
      end loop;
      if (I > A'Last) /= (J > B'Last) then
         return I > A'Last;
      end if;
      return A < B;
   end Before;

   --  The names in Folder (not hidden), sorted by Before.
   type Name_Array is array (Positive range <>) of Unbounded_String;
   function "<" (A, B : Unbounded_String) return Boolean is (Before (To_String (A), To_String (B)));
   procedure Sort is new Ada.Containers.Generic_Array_Sort (Positive, Unbounded_String, Name_Array);

   function Names_In (Folder : String) return Name_Array is
      Found : Line_Vectors.Vector;
      S     : Search_Type;
      E     : Directory_Entry_Type;
   begin
      Start_Search (S, Folder, "");
      while More_Entries (S) loop
         Get_Next_Entry (S, E);
         declare
            N : constant String := Simple_Name (E);
         begin
            if N'Length > 0 and then N (N'First) /= '.' then
               Found.Append (To_Unbounded_String (N));
            end if;
         end;
      end loop;
      End_Search (S);
      declare
         A : Name_Array (1 .. Natural (Found.Length));
      begin
         for K in A'Range loop
            A (K) := Found (K);
         end loop;
         Sort (A);
         return A;
      end;
   exception
      when others =>
         return A : Name_Array (1 .. 0);
   end Names_In;

   --  The depth-first walk of book/ (section 3): a folder is a heading
   --  (its metadata's Title, else its name), then its entries.
   procedure Walk (B : in out Book; Folder : String; Depth : Natural) is
   begin
      for N of Names_In (Folder) loop
         exit when Natural (B.Entries.Length) >= Most_Entries;
         declare
            Full : constant String := Folder & "/" & To_String (N);
         begin
            if Kind (Full) = Directory then
               declare
                  T : constant String := Field_Of (Full & "/metadata.md", "Title");
               begin
                  B.Entries.Append (Book_Entry'(Kind => Heading_Entry, Depth => Depth, Sheet => 0,
                                     Path => Null_Unbounded_String,
                                     Title => To_Unbounded_String
                                       (if T /= "" then T else Fallback_Title (To_String (N)))));
               end;
               Walk (B, Full, Depth + 1);
            elsif Lector.Tree.Is_Markdown (To_String (N)) and then To_String (N) /= "metadata.md" then
               B.Entries.Append (Book_Entry'(Kind => Chapter_Entry, Depth => Depth, Sheet => 0,
                                  Path => To_Unbounded_String (Full),
                                  Title => To_Unbounded_String (Title_Of (Full))));
            end if;
         end;
      end loop;
   exception
      when others => null;   --  a folder that cannot be read: what was found so far
   end Walk;

   --  contents.md (section 4): "- [Title](book/...)" is a chapter, "- Text"
   --  a heading; two spaces of indent a level. A file listed twice is read
   --  once, at its first place.
   procedure Read_Contents (B : in out Book; File : String) is
      Root : constant String := To_String (B.Root);
   begin
      for L of Lines_Of (File) loop
         exit when Natural (B.Entries.Length) >= Most_Entries;
         declare
            S      : constant String := To_String (L);
            Indent : Natural := 0;
            K      : Positive := S'First;
         begin
            while K <= S'Last and then S (K) = ' ' loop
               Indent := Indent + 1;
               K := K + 1;
            end loop;
            if K + 1 <= S'Last and then S (K) in '-' | '*' | '+' and then S (K + 1) = ' ' then
               declare
                  Item  : constant String := Trim (S (K + 2 .. S'Last), Ada.Strings.Both);
                  Close : constant Natural := Index (Item, "](");
                  Ends  : constant Natural := (if Close > 0 then Index (Item, ")", Close) else 0);
               begin
                  if Item'Length > 0 and then Item (Item'First) = '[' and then Close > 0 and then Ends > 0 then
                     declare
                        Link : constant String := Item (Close + 2 .. Ends - 1);
                        Full : constant String := Root & "/" & Link;
                     begin
                        if Link'Length > 8 and then Link (Link'First .. Link'First + 4) = "book/"
                          and then Index (Link, "..") = 0
                          and then Lector.Tree.Is_Markdown (Link)
                          and then Exists (Full)
                          and then Chapter_Index (B, Full) = 0
                        then
                           B.Entries.Append (Book_Entry'(Kind => Chapter_Entry, Depth => Indent / 2, Sheet => 0,
                                              Path => To_Unbounded_String (Full),
                                              Title => To_Unbounded_String (Item (Item'First + 1 .. Close - 1))));
                        end if;
                     end;
                  elsif Item'Length > 0 then
                     B.Entries.Append (Book_Entry'(Kind => Heading_Entry, Depth => Indent / 2, Sheet => 0,
                                        Path => Null_Unbounded_String, Title => To_Unbounded_String (Item)));
                  end if;
               end;
            end if;
         end;
      end loop;
   end Read_Contents;

   function Is_Book (Folder : String) return Boolean is
     (Exists (Folder & "/metadata.md") and then Exists (Folder & "/book")
      and then Kind (Folder & "/book") = Directory
      and then Index (To_Lower (Field_Of (Folder & "/metadata.md", "Format")), "mdeb") = 1);

   function Root_Of (Path : String) return String is
      Here : Unbounded_String;
   begin
      if Path = "" or else not Exists (Path) then
         return "";
      end if;
      Here := To_Unbounded_String (Full_Name (Path));
      for Up in 1 .. 64 loop   --  no deeper book than this
         declare
            H : constant String := To_String (Here);
         begin
            if Kind (H) = Directory and then Is_Book (H) then
               return H;
            end if;
            exit when H = "/" or else H = "";
            Here := To_Unbounded_String (Containing_Directory (H));
         end;
      end loop;
      return "";
   exception
      when others => return "";
   end Root_Of;

   procedure Load_Marks (B : in out Book);

   procedure Open (B : out Book; Root : String) is
      Id : constant String := Field_Of (Root & "/metadata.md", "Identifier");
   begin
      B := (Root => To_Unbounded_String (Root),
            Title => To_Unbounded_String (Field_Of (Root & "/metadata.md", "Title")),
            Identifier => To_Unbounded_String (if Id /= "" then Id else Root),
            others => <>);
      if Length (B.Title) = 0 then
         B.Title := To_Unbounded_String (Fallback_Title (Simple_Name (Root)));
      end if;
      B.Entries.Append (Book_Entry'(Kind => Chapter_Entry, Depth => 0, Sheet => 0,
                         Path => To_Unbounded_String (Root & "/metadata.md"),
                         Title => To_Unbounded_String ("Book details")));
      if Exists (Root & "/contents.md") then
         Read_Contents (B, Root & "/contents.md");
      else
         Walk (B, Root & "/book", 0);
      end if;
      Load_Marks (B);
   end Open;

   function Chapter_Index (B : Book; Path : String) return Natural is
   begin
      for K in 1 .. Natural (B.Entries.Length) loop
         if B.Entries (K).Kind = Chapter_Entry and then To_String (B.Entries (K).Path) = Path then
            return K;
         end if;
      end loop;
      return 0;
   end Chapter_Index;

   function Step_Chapter (B : Book; From : Natural; By : Integer) return Natural is
      K    : Integer := From;
      Left : Natural := abs By;
      Dir  : constant Integer := (if By < 0 then -1 else 1);
   begin
      while Left > 0 loop
         K := K + Dir;
         if K < 1 or else K > Natural (B.Entries.Length) then
            return 0;
         end if;
         if B.Entries (K).Kind = Chapter_Entry then
            Left := Left - 1;
         end if;
      end loop;
      return (if K in 1 .. Natural (B.Entries.Length) then K else 0);
   end Step_Chapter;

   function Opening_Chapter (B : Book) return Natural is
      Next : constant Natural := Step_Chapter (B, 1, 1);
   begin
      return (if Next > 0 then Next elsif B.Entries.Is_Empty then 0 else 1);
   end Opening_Chapter;

   ------------------------------------------------------ places and marks

   function Place_Key (B : Book) return String is ("book place " & To_String (B.Identifier));
   function Marks_Key (B : Book) return String is ("book marks " & To_String (B.Identifier));

   --  A path inside the book, as kept: from the book's folder.
   function Inside (B : Book; Path : String) return String is
      R : constant String := To_String (B.Root) & "/";
   begin
      return (if Path'Length > R'Length and then Path (Path'First .. Path'First + R'Length - 1) = R
              then Path (Path'First + R'Length .. Path'Last) else Path);
   end Inside;

   procedure Remember (B : Book; Path : String; Sheet : Natural) is
   begin
      if Is_Open (B) and then Chapter_Index (B, Path) > 0 then
         Scriptor.Recovery.Set_Setting (Place_Key (B), Inside (B, Path) & "|" & Trim (Sheet'Image, Ada.Strings.Left));
      end if;
   end Remember;

   --  "a|1|b|2": pairs of a path inside the book and a sheet.
   procedure Each_Pair (S : String; Pair : not null access procedure (Path : String; Sheet : Natural)) is
      First : Positive := S'First;
      Path  : Unbounded_String;
      Odd   : Boolean := True;
   begin
      for K in S'First .. S'Last + 1 loop
         if K > S'Last or else S (K) = '|' then
            declare
               Part : constant String := S (First .. K - 1);
            begin
               if Odd then
                  Path := To_Unbounded_String (Part);
               elsif Part'Length in 1 .. 6 and then (for all Ch of Part => Is_Digit (Ch)) then
                  Pair (To_String (Path), Natural'Value (Part));
               end if;
            end;
            Odd := not Odd;
            First := K + 1;
         end if;
      end loop;
   end Each_Pair;

   procedure Recall (B : Book; Path : out Unbounded_String; Sheet : out Natural) is
      procedure Found (P : String; N : Natural) is
         Full : constant String := To_String (B.Root) & "/" & P;
      begin
         if Chapter_Index (B, Full) > 0 then
            Path := To_Unbounded_String (Full);
            Sheet := N;
         end if;
      end Found;
   begin
      Path := Null_Unbounded_String;
      Sheet := 0;
      if Is_Open (B) then
         Each_Pair (Scriptor.Recovery.Setting (Place_Key (B)), Found'Access);
      end if;
   end Recall;

   procedure Load_Marks (B : in out Book) is
      procedure Found (P : String; N : Natural) is
         Full : constant String := To_String (B.Root) & "/" & P;
         K    : constant Natural := Chapter_Index (B, Full);
      begin
         if K > 0 then
            B.Marks.Append (Book_Entry'(Kind => Bookmark_Entry, Depth => 0, Sheet => N,
                                        Path => To_Unbounded_String (Full),
                             Title => B.Entries (K).Title));
         end if;
      end Found;
   begin
      B.Marks.Clear;
      Each_Pair (Scriptor.Recovery.Setting (Marks_Key (B)), Found'Access);
   end Load_Marks;

   procedure Save_Marks (B : Book) is
      S : Unbounded_String;
   begin
      for M of B.Marks loop
         if Length (S) > 0 then
            Append (S, "|");
         end if;
         Append (S, Inside (B, To_String (M.Path)) & "|" & Trim (M.Sheet'Image, Ada.Strings.Left));
      end loop;
      Scriptor.Recovery.Set_Setting (Marks_Key (B), To_String (S));
   end Save_Marks;

   function Is_Marked (B : Book; Path : String; Sheet : Natural) return Boolean is
     (for some M of B.Marks => To_String (M.Path) = Path and then M.Sheet = Sheet);

   procedure Toggle_Mark (B : in out Book; Path : String; Sheet : Natural; Added : out Boolean) is
      K : constant Natural := Chapter_Index (B, Path);
   begin
      Added := False;
      if K = 0 then
         return;
      end if;
      for I in 1 .. Natural (B.Marks.Length) loop
         if To_String (B.Marks (I).Path) = Path and then B.Marks (I).Sheet = Sheet then
            B.Marks.Delete (I);
            Save_Marks (B);
            return;
         end if;
      end loop;
      B.Marks.Append (Book_Entry'(Kind => Bookmark_Entry, Depth => 0, Sheet => Sheet,
                                  Path => To_Unbounded_String (Path),
                       Title => B.Entries (K).Title));
      Save_Marks (B);
      Added := True;
   end Toggle_Mark;

   --------------------------------------------------------------- the panel

   function Rows (B : Book) return Natural is
     (Natural (B.Entries.Length) + (if B.Marks.Is_Empty then 0 else 1 + Natural (B.Marks.Length)));

   function Row (B : Book; I : Positive) return Book_Entry is
      N : constant Natural := Natural (B.Entries.Length);
   begin
      if I <= N then
         return B.Entries (I);
      elsif I = N + 1 then
         return (Kind => Heading_Entry, Depth => 0, Sheet => 0, Path => Null_Unbounded_String,
                 Title => To_Unbounded_String ("Bookmarks"));
      else
         return B.Marks (I - N - 1);
      end if;
   end Row;

   procedure Move (B : in out Book; By : Integer) is
      Last : constant Natural := Rows (B);
   begin
      if Last = 0 then
         return;
      end if;
      B.Cursor := Natural (Integer'Max (1, Integer'Min (Last, Integer'Max (1, B.Cursor) + By)));
   end Move;

   function Row_Height (S : Style) return Positive is (S.Regular.Line_Height * 4 / 3);

   function Row_At (B : Book; S : Style; Area : Rect; X, Y : Coord) return Natural is
   begin
      if not Contains (Area, X, Y) then
         return 0;
      end if;
      return N : Natural := B.Top + (Y - Area.Y) / Row_Height (S) do
         if N > Rows (B) then
            N := 0;
         end if;
      end return;
   end Row_At;

   procedure Draw (B : in out Book; S : in out Style; C : in out Canvas; Area : Rect;
                   Shown : String; Focused : Boolean)
   is
      G      : constant Positive := Gap (S);
      High   : constant Positive := Row_Height (S);
      Fits   : constant Positive := Positive'Max (1, Area.Height / High);
      Indent : constant Positive := S.Regular.Width ("MM");
      Saved  : constant Rect := C.Clip;
      Last   : constant Natural := Rows (B);
   begin
      if B.Cursor > 0 then
         if B.Cursor < B.Top then
            B.Top := B.Cursor;
         elsif B.Cursor >= B.Top + Fits then
            B.Top := B.Cursor - Fits + 1;
         end if;
      end if;
      B.Top := Positive'Max (1, Integer'Min (B.Top, Last - Fits + 1));
      C.Set_Clip (Intersection (Saved, Area));
      declare
         Y : Integer := Area.Y;
      begin
         for I in B.Top .. Last loop
            exit when Y >= Area.Y + Area.Height;
            declare
               R    : constant Book_Entry := Row (B, I);
               Line : constant Rect := Intersection (Area, (Area.X, Y, Area.Width, High));
               Text : constant Integer := Y + (High - S.Regular.Line_Height) / 2;
               X    : constant Integer := Area.X + G / 2 + R.Depth * Indent;
               Here : constant Boolean := R.Kind = Chapter_Entry and then To_String (R.Path) = Shown;
               Name : constant String :=
                 (case R.Kind is
                     when Bookmark_Entry =>
                        To_String (R.Title) & ", page" & Positive'Image (R.Sheet + 1),
                     when others => To_String (R.Title));
               Room : constant Integer := Area.X + Area.Width - X - G / 2;
            begin
               if I = B.Cursor then
                  C.Fill (Line, (if Focused then S.Look.Bar else S.Look.Ground));
                  C.Fill (Take_Left (Line, Natural'Min (Line.Width, 3 * S.Unit)),
                          (if Focused then S.Look.Accent else S.Look.Line));
               end if;
               if Room > 0 then
                  if R.Kind = Heading_Entry or else Here then
                     S.Bold.Draw (C, X, Text, Tabula.Texts.Shorten (S.Bold, Name, Room),
                                  (if Here then S.Look.Emphasis
                                   elsif R.Kind = Heading_Entry then S.Look.Label else S.Look.Ink));
                  else
                     S.Regular.Draw (C, X, Text, Tabula.Texts.Shorten (S.Regular, Name, Room), S.Look.Ink);
                  end if;
               end if;
            end;
            Y := Y + High;
         end loop;
      end;
      if B.Top > 1 then
         C.Fill (Take_Top (Area, S.Unit), S.Look.Line);
      end if;
      if B.Top + Fits <= Last then
         C.Fill ((Area.X, Area.Y + Area.Height - S.Unit, Area.Width, S.Unit), S.Look.Line);
      end if;
      C.Set_Clip (Saved);
   end Draw;

end Scriptor.Books;
