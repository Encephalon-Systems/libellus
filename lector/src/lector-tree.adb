with Ada.Characters.Handling; use Ada.Characters.Handling;
with Ada.Directories;         use Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Tabula.Texts;

package body Lector.Tree is

   function Is_Markdown (Name : String) return Boolean is
      L : constant String := To_Lower (Name);
      function Ends (S : String) return Boolean
      is (L'Length > S'Length and then L (L'Last - S'Length + 1 .. L'Last) = S);
   begin
      return Ends (".md") or else Ends (".markdown");
   end Is_Markdown;

   function Name_Of (R : Row) return String
   is (case R.Kind is
          when Parent_Row => "..",
          when others     => Simple_Name (R.Path));

   --  Folders first, then documents, each by name.
   function Before (A, B : Row) return Boolean is
      NA : constant String := Name_Of (A);
      NB : constant String := Name_Of (B);
   begin
      if A.Kind /= B.Kind then
         return A.Kind < B.Kind;
      elsif To_Lower (NA) /= To_Lower (NB) then
         return To_Lower (NA) < To_Lower (NB);
      else
         return NA < NB;
      end if;
   end Before;

   package Sorting is new Row_Vectors.Generic_Sorting (Before);

   function Title_Of (Path : String) return String is
      use Ada.Strings.Fixed;
      F : Ada.Text_IO.File_Type;

      --  The first heading in File's first lines (# to ######), or the
      --  value of a "| Title | ... |" row when Table; "" when none.
      function First_In (File : String; Table : Boolean) return String is
      begin
         if not Exists (File) or else Kind (File) /= Ordinary_File then
            return "";
         end if;
         Ada.Text_IO.Open (F, Ada.Text_IO.In_File, File);
         for N in 1 .. 60 loop
            exit when Ada.Text_IO.End_Of_File (F);
            declare
               L : constant String := Trim (Ada.Text_IO.Get_Line (F), Ada.Strings.Both);
               K : Natural := L'First;
            begin
               if Table then
                  if L'Length > 2 and then L (L'First) = '|' then
                     declare
                        B2 : constant Natural := Index (L (L'First + 1 .. L'Last), "|");
                        B3 : constant Natural := (if B2 > 0 then Index (L (B2 + 1 .. L'Last), "|") else 0);
                     begin
                        if B2 > 0 and then To_Lower (Trim (L (L'First + 1 .. B2 - 1), Ada.Strings.Both)) = "title"
                        then
                           Ada.Text_IO.Close (F);
                           return Trim (L (B2 + 1 .. (if B3 > 0 then B3 - 1 else L'Last)), Ada.Strings.Both);
                        end if;
                     end;
                  end if;
               else
                  while K <= L'Last and then L (K) = '#' loop
                     K := K + 1;
                  end loop;
                  if K > L'First and then K - L'First <= 6 and then K < L'Last and then L (K) = ' ' then
                     declare
                        T : constant String := Trim (L (K + 1 .. L'Last), Ada.Strings.Both);
                     begin
                        if T /= "" then
                           Ada.Text_IO.Close (F);
                           return T;
                        end if;
                     end;
                  end if;
               end if;
            end;
         end loop;
         Ada.Text_IO.Close (F);
         return "";
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
            return "";
      end First_In;
   begin
      if Exists (Path) and then Kind (Path) = Directory then
         declare
            T : constant String := First_In (Path & "/metadata.md", Table => True);
         begin
            return (if T /= "" then T else Simple_Name (Path));
         end;
      end if;
      declare
         T : constant String := First_In (Path, Table => False);
      begin
         return (if T /= "" then T else Simple_Name (Path));
      end;
   exception
      when others => return Path;
   end Title_Of;

   --  The entries of Folder, Depth deep, sorted.
   function Entries (Folder : String; Depth : Natural) return Row_Vectors.Vector is
      Result : Row_Vectors.Vector;
      S      : Search_Type;
      E      : Directory_Entry_Type;
   begin
      Start_Search (S, Folder, "", [Directory | Ordinary_File => True, others => False]);
      while More_Entries (S) and then Natural (Result.Length) < Most loop
         Get_Next_Entry (S, E);
         declare
            Name : constant String := Simple_Name (E);
            Full : constant String := Full_Name (E);
         begin
            if Name'Length > 0 and then Name (Name'First) /= '.' then
               if Kind (E) = Directory then
                  Result.Append (Row'(Full'Length, Folder_Row, Depth, False, False, Full,
                                      To_Unbounded_String (Title_Of (Full))));
               elsif Is_Markdown (Name) then
                  Result.Append (Row'(Full'Length, File_Row, Depth, False, False, Full,
                                      To_Unbounded_String (Title_Of (Full))));
               end if;
            end if;
         end;
      end loop;
      End_Search (S);
      Sorting.Sort (Result);
      return Result;
   exception
      when Name_Error | Use_Error =>
         return Result;   --  gone, or not ours to read
   end Entries;

   function Folder_Of (F : Files) return String
   is (if F.Folder.Is_Empty then "" else F.Folder (1).Path);

   procedure Open_Row (F : in out Files; I : Positive) is
      R    : constant Row := F.Rows (I);
      Kids : constant Row_Vectors.Vector := Entries (R.Path, R.Depth + 1);
   begin
      F.Rows (I).Open := True;
      F.Rows (I).Empty := Kids.Is_Empty;
      if I = F.Rows.Last_Index then
         F.Rows.Append (Kids);
      else
         F.Rows.Insert (I + 1, Kids);
      end if;
   end Open_Row;

   procedure Close_Row (F : in out Files; I : Positive) is
      Depth : constant Natural := F.Rows (I).Depth;
      Last  : Natural := I;
   begin
      while Last < F.Rows.Last_Index and then F.Rows (Last + 1).Depth > Depth loop
         Last := Last + 1;
      end loop;
      if Last > I then
         F.Rows.Delete (I + 1, Ada.Containers.Count_Type (Last - I));
      end if;
      F.Rows (I).Open := False;
      if F.Cursor > I then
         F.Cursor := (if F.Cursor <= Last then I else F.Cursor - (Last - I));
      end if;
   end Close_Row;

   procedure Toggle (F : in out Files; I : Positive) is
   begin
      if F.Rows (I).Kind = Folder_Row then
         if F.Rows (I).Open then
            Close_Row (F, I);
         else
            Open_Row (F, I);
         end if;
      end if;
   end Toggle;

   --  Whether Path is Folder or lies under it.
   function Under (Path, Folder : String) return Boolean
   is (Path = Folder
       or else (Path'Length > Folder'Length
                and then Path (Path'First .. Path'First + Folder'Length - 1) = Folder
                and then Path (Path'First + Folder'Length) = '/'));

   procedure Reveal (F : in out Files; Path : String) is
      I : Positive := 1;
   begin
      while I <= F.Rows.Last_Index loop
         declare
            R : constant Row := F.Rows (I);
         begin
            if R.Kind /= Parent_Row and then R.Path = Path then
               F.Cursor := I;
               return;
            elsif R.Kind = Folder_Row and then Under (Path, R.Path) and then not R.Open then
               Open_Row (F, I);
            end if;
         end;
         I := I + 1;
      end loop;
   end Reveal;

   procedure Load (F : in out Files; Folder : String; Open_Too : String := "") is
      Full : constant String := Full_Name (Folder);
      Up   : Boolean := True;
   begin
      begin
         Up := Containing_Directory (Full) /= Full;
      exception
         when Use_Error => Up := False;   --  the root has none
      end;
      F.Folder.Clear;
      F.Folder.Append (Row'(Full'Length, Folder_Row, 0, True, False, Full, To_Unbounded_String (Title_Of (Full))));
      F.Rows := Entries (Full, 0);
      if Up then
         F.Rows.Prepend (Row'(Full'Length, Parent_Row, 0, False, False, Full, Null_Unbounded_String));
      end if;
      F.Cursor := (if F.Rows.Is_Empty then 0 else 1);
      F.Top := 1;
      if Open_Too /= "" then
         Reveal (F, Open_Too);
         --  Reveal opened the way down; the folder itself is shown closed.
         if F.Cursor > 0 and then F.Rows (F.Cursor).Kind = Folder_Row and then F.Rows (F.Cursor).Path = Open_Too
           and then F.Rows (F.Cursor).Open
         then
            Close_Row (F, F.Cursor);
         end if;
      end if;
   end Load;

   procedure Move (F : in out Files; By : Integer) is
   begin
      if not F.Rows.Is_Empty then
         F.Cursor := Natural (Integer'Max (1, Integer'Min (F.Rows.Last_Index, Integer (F.Cursor) + By)));
      end if;
   end Move;

   procedure Left (F : in out Files) is
   begin
      if F.Cursor = 0 then
         return;
      end if;
      declare
         R : constant Row := F.Rows (F.Cursor);
      begin
         if R.Kind = Folder_Row and then R.Open then
            Close_Row (F, F.Cursor);
         elsif R.Depth > 0 then
            for I in reverse 1 .. F.Cursor - 1 loop
               if F.Rows (I).Depth < R.Depth then
                  F.Cursor := I;
                  return;
               end if;
            end loop;
         end if;
      end;
   end Left;

   function Row_Height (S : Style) return Positive is (S.Regular.Line_Height * 4 / 3);

   function Row_At (F : Files; S : Style; Area : Rect; X, Y : Coord) return Natural is
   begin
      if not Contains (Area, X, Y) then
         return 0;
      end if;
      return N : Natural := F.Top + (Y - Area.Y) / Row_Height (S) do
         if N > F.Rows.Last_Index then
            N := 0;
         end if;
      end return;
   end Row_At;

   procedure Draw (F : in out Files; S : in out Style; C : in out Canvas; Area : Rect;
                   Shown : String; Focused : Boolean)
   is
      G      : constant Positive := Gap (S);
      High   : constant Positive := Row_Height (S);
      Fits   : constant Positive := Positive'Max (1, Area.Height / High);
      Indent : constant Positive := S.Regular.Width ("MM");
      Button : constant Positive := S.Regular.Width ("▾ ");
      Saved  : constant Rect := C.Clip;
   begin
      --  The cursor in view.
      if F.Cursor > 0 then
         if F.Cursor < F.Top then
            F.Top := F.Cursor;
         elsif F.Cursor >= F.Top + Fits then
            F.Top := F.Cursor - Fits + 1;
         end if;
      end if;
      F.Top := Positive'Max (1, Integer'Min (F.Top, F.Rows.Last_Index - Fits + 1));
      C.Set_Clip (Intersection (Saved, Area));
      declare
         Y : Integer := Area.Y;
      begin
         for I in F.Top .. F.Rows.Last_Index loop
            exit when Y >= Area.Y + Area.Height;
            declare
               R     : constant Row := F.Rows (I);
               Line  : constant Rect := Intersection (Area, (Area.X, Y, Area.Width, High));
               Text  : constant Integer := Y + (High - S.Regular.Line_Height) / 2;
               X     : constant Integer := Area.X + G / 2 + R.Depth * Indent;
               Mine  : constant Boolean := I = F.Cursor;
               Here  : constant Boolean := R.Kind = File_Row and then R.Path = Shown;
               Room  : constant Integer := Area.X + Area.Width - (X + Button) - G / 2;
               Name  : constant String :=
                 (case R.Kind is
                     when Parent_Row => ".. (up a folder)",
                     when Folder_Row => To_String (R.Title) & (if R.Open and then R.Empty then "  (empty)" else ""),
                     when File_Row   => To_String (R.Title));
            begin
               if Mine then
                  C.Fill (Line, (if Focused then S.Look.Bar else S.Look.Ground));
                  C.Fill (Take_Left (Line, Natural'Min (Line.Width, 3 * S.Unit)),
                          (if Focused then S.Look.Accent else S.Look.Line));
               end if;
               case R.Kind is
                  when Folder_Row =>
                     --  The drop-down button.
                     S.Regular.Draw (C, X, Text, (if R.Open then "▾" else "▸"), S.Look.Accent);
                  when Parent_Row =>
                     S.Regular.Draw (C, X, Text, "↑", S.Look.Label);
                  when File_Row =>
                     null;
               end case;
               if Room > 0 then
                  declare
                     Strong : constant Boolean := Here or else R.Kind = Folder_Row;
                  begin
                     if Strong then
                        declare
                           Cut : constant String := Tabula.Texts.Shorten (S.Bold, Name, Room);
                        begin
                           S.Bold.Draw (C, X + Button, Text, Cut, (if Here then S.Look.Emphasis else S.Look.Ink));
                        end;
                     else
                        declare
                           Cut : constant String := Tabula.Texts.Shorten (S.Regular, Name, Room);
                        begin
                           S.Regular.Draw (C, X + Button, Text, Cut,
                                           (if R.Kind = Parent_Row then S.Look.Label else S.Look.Ink));
                        end;
                     end if;
                  end;
               end if;
            end;
            Y := Y + High;
         end loop;
      end;
      --  More above or below: a thin line says so.
      if F.Top > 1 then
         C.Fill (Take_Top (Area, S.Unit), S.Look.Line);
      end if;
      if F.Top + Fits <= F.Rows.Last_Index then
         C.Fill ((Area.X, Area.Y + Area.Height - S.Unit, Area.Width, S.Unit), S.Look.Line);
      end if;
      C.Set_Clip (Saved);
   end Draw;

end Lector.Tree;
