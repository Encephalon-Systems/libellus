--  A Markdown document typed on the left, and on the right the page that
--  Libellus reads from it, drawn as Lector draws it, as it is typed.
--
--    scriptor FILE                       FILE, which need not exist yet
--    scriptor [FOLDER]                   choose a document from the folder's tree
--    scriptor FILE --shot OUT.ppm [W H]  drawn without a display, saved (a test)
--    ... --keys "type:Hello enter ctrl+s"   what the user does first (a test)
--    ... --frames N                      leave after N frames (a test)
--    ... --no-files                      without the list of files
--
--  It is a document editor: what is typed goes on the drawn page, where
--  the cursor is, and the Markdown it is written in stays out of sight
--  until the Markdown button shows it beside the page (where it can be
--  typed in too). Everything that changes the text has a button or a
--  menu item on the toolbar, so no Markdown need be known. As in a word
--  processor, menus keep it to one row: File (open, save, the files
--  beside the page, quit), Edit (undo, redo, cut, copy, paste, select
--  all), the paragraph's style (Paragraph, Heading 1 to 6, named for the
--  style at the cursor), Format (bold, italic, and underline, strike,
--  highlight written as <u>, <s>, <mark>, the HTML a CommonMark reader
--  keeps) and Lists (bullets, numbers, none, indent). Code, Quote, Code
--  block, Link, Picture and Line are buttons of their own.
--
--  Keys: typing, Backspace, Delete, the arrows, Home, End, Page Up/Down;
--  with Shift they select; Ctrl+Home, Ctrl+End go to either end. Ctrl+A
--  selects all; Ctrl+X, Ctrl+C, Ctrl+V; Ctrl+Z undoes and Ctrl+Y (or
--  Ctrl+Shift+Z) redoes; Ctrl+S saves, and Ctrl+Shift+S saves as
--  (anywhere, a flash drive too; Tab completes the name); Ctrl+B bold,
--  Ctrl+I italic, Ctrl+U underline, Ctrl+E code, Ctrl+K a link. Ctrl+O goes to the files and Esc comes back. Esc
--  leaves. Alt+F opens the File menu; in a menu, Up and Down choose,
--  Enter does it, Left and Right go to the menu beside it, Esc closes it.
--  On a list item, Tab nests it under the item before it and Shift+Tab
--  takes it up a level (Lists: Indent more, Indent less), the items under
--  it with it; so do Enter on an empty nested item and Backspace at the
--  start of one.
--  Nothing is lost unasked: leaving, or opening another document, with
--  unsaved changes asks for the same key again first.
with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Calendar;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with GNAT.OS_Lib;
with Fenestra.Geometry;     use Fenestra.Geometry;
with Fenestra.Widgets;
with Libellus.Blocks;       use Libellus.Blocks;
with Libellus.Inlines;
with Tabula.Canvases;       use Tabula.Canvases;
with Tabula.Fonts;          use Tabula.Fonts;
with Tabula.Widgets;        use Tabula.Widgets;
with Tabula.Windows;        use Tabula.Windows;
with Lector.Pages;          use Lector.Pages;
with Lector.Asking;
with Scriptor.Recovery;
with Lector.Pictures;
with Lector.Tree;
use type Lector.Tree.Row_Kind;
with Scriptor.Buffers;      use Scriptor.Buffers;
with Scriptor.Books;
use type Scriptor.Books.Entry_Kind;

procedure Scriptor.Main is

   --  Larger documents are not opened: Libellus would need several times
   --  this in memory, read again at every change.
   Largest : constant := 16 * 1024 * 1024;

   Tab_Width : constant := 4;   --  columns, where a tab character is shown

   type Document_Access is access Libellus.Blocks.Document;
   type Content_Access is access Libellus.Inlines.Content;
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Blocks.Document, Document_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Inlines.Content, Content_Access);

   procedure Usage is
   begin
      Ada.Text_IO.Put_Line ("usage: scriptor [FILE | FOLDER] [--shot OUT.ppm [WIDTH HEIGHT]] "
                            & "[--frames N] [--no-files] [--keys KEYS [--then-wait]]");
      Set_Exit_Status (Failure);
   end Usage;

   function Option (Name : String) return Natural is
   begin
      for I in 1 .. Argument_Count loop
         if Argument (I) = Name then
            return I;
         end if;
      end loop;
      return 0;
   end Option;

   Named : constant String :=
     (if Argument_Count >= 1 and then Argument (1) (Argument (1)'First) /= '-'
      then Argument (1) else Ada.Directories.Current_Directory);

   B       : Buffer;
   Path    : Unbounded_String;    --  the document edited, "" for none
   Note_Is : Unbounded_String;    --  a message for the status bar, until the next key

   --  What Libellus read, and the text it read it from (its Version).
   D       : Document_Access;
   Text    : Content_Access;
   Read_At : Integer := -1;
   Source  : Unbounded_String;

   Files : Lector.Tree.Files;
   P     : Page;
   Mono  : Font;
   C     : Canvas;

   --  Pictures on the web: fetched only if the writer says so, for each document.
   Web_Box      : Lector.Asking.Box;

   --  Unsaved work, kept a few seconds after each change (Scriptor.Recovery),
   --  and offered back when the document is next opened.
   Quiet_For    : constant Duration := 2.0;    --  after the last change
   Kept_Within  : constant Duration := 30.0;   --  however long the typing goes on
   Recover_Box  : Lector.Asking.Box;
   Recovered    : Unbounded_String;           --  the work the box offers
   Kept_Version : Natural := Natural'Last;    --  the text last kept, by Version
   Seen_Version : Natural := Natural'Last;
   Changed_At   : Ada.Calendar.Time := Ada.Calendar.Clock;   --  the last change
   Unkept_Since : Ada.Calendar.Time := Ada.Calendar.Clock;   --  the first change not kept
   Copy_Kept    : Boolean := False;           --  a copy of this document is in the state folder
   --  Save automatically (File menu): the document itself is saved once
   --  the changes have been quiet, remembered between uses.
   Auto_Save    : Boolean := Scriptor.Recovery.Setting ("autosave") = "on";
   Web_Answered : Boolean := False;
   Seen_Arrived : Natural := 0;

   Show_Files : Boolean := Option ("--no-files") = 0;
   In_Files   : Boolean := False;
   Files_Area : Rect := (0, 0, 0, 0);
   Edit_Area  : Rect := (0, 0, 0, 0);   --  the text, inside its panel
   Page_Area  : Rect := (0, 0, 0, 0);   --  the page's text column: what Lector lays out
   Desk_Area  : Rect := (0, 0, 0, 0);   --  the whole panel the sheets lie on
   Font_Pixels : Positive := 16;        --  the body text's size, for the size of a sheet
   --  The cursor blinks: shown for half a second, hidden for half, and
   --  shown again at once when the user does anything.
   Blink_On    : Boolean := True;
   Blink_Time  : constant Duration := 0.53;
   Blink_Since : Ada.Calendar.Time := Ada.Calendar.Clock;   --  the last key or click
   Pointer_X, Pointer_Y : Integer := -1;
   Dragging   : Boolean := False;
   Show_Markdown : Boolean := False;   --  the Markdown beside the page
   On_Page    : Boolean := True;       --  the keys go to the page, not the Markdown
   Page_Drag  : Boolean := False;
   Goal_X     : Integer := -1;         --  where Up and Down keep to on the page, -1 for none
   To_Caret   : Boolean := False;      --  scroll the page to the cursor when it is next drawn

   --  Link and Picture ask where to, on the status bar; New asks for a name.
   type Asking_For is (No_Address, Link_Address, Picture_Address, New_Name, Save_As_Name, Find_Text);
   Address_For : Asking_For := No_Address;
   --  While a name is asked for: what Tab found, a folder that is not
   --  there, or the drives; shown in place of the keys until the next key.
   Prompt_Note   : Unbounded_String;
   --  A file Save as would replace, once Enter has been pressed for it.
   Replace_Asked : Unbounded_String;
   Address     : Fenestra.Widgets.Text_Input;
   --  Find (Ctrl+F) and Replace (Ctrl+H), on the status bar: what is
   --  looked for, and what replaces it; both kept between uses.
   Looked_For  : Fenestra.Widgets.Text_Input;
   Put_Instead : Fenestra.Widgets.Text_Input;
   Replacing   : Boolean := False;   --  the second field is shown
   In_Replace  : Boolean := False;   --  the keys go to it

   --  A .mdeb book, when the document is one of its chapters: the side
   --  panel shows its contents (Ctrl+T: the files instead), and the
   --  reading mode turns its pages a sheet at a time, chapter after chapter.
   Title_Shown   : Unbounded_String;   --  the document's title, for the title bar
   Bk            : Scriptor.Books.Book;
   Show_Contents : Boolean := False;
   Reading       : Boolean := False;   --  pages turned, nothing typed, no cursor
   Reading_Sheet : Natural := 0;       --  the sheet read, from 0
   Want_Sheet    : Integer := -1;      --  once laid out, go to this sheet; -2 the last
   Sheet_Step    : Natural := 0;       --  from one sheet's top to the next's, in pixels
   Sheet_Count   : Positive := 1;

   Top_Line   : Positive := 1;     --  the first line shown
   Left_Px    : Natural := 0;      --  the text scrolled to the left, in pixels
   Rows_Shown : Positive := 1;
   Scroll     : Natural := 0;      --  the page's
   Page_Shown : Natural := 0;
   Follow     : Boolean := True;   --  the page keeps up with the cursor
   Gutter     : Natural := 0;

   --  The toolbar: a button for everything that changes the text.
   --  The menus (File, Edit, Style, Format, Lists) open below their
   --  buttons; the rest act at once.
   type Action is
     (File_Button, Edit_Button, Markdown_Button,
      Style_Button, Format_Button, Code_Button,
      Lists_Button, Quote_Button, Code_Block_Button, Link_Button, Picture_Button,
      Rule_Button, Read_Button);
   subtype Menu_Button is Action
   with Static_Predicate => Menu_Button in File_Button | Edit_Button | Style_Button | Format_Button | Lists_Button;

   --  A button's name (what --keys calls it); Face is what it shows.
   function Label (A : Action) return String
   is (case A is
          when File_Button => "File", when Edit_Button => "Edit", when Markdown_Button => "Markdown",
          when Style_Button => "Style",
          when Code_Button => "Code",
          when Format_Button => "Format",
          when Lists_Button => "Lists", when Quote_Button => "Quote",
          when Code_Block_Button => "Code block", when Link_Button => "Link",
          when Picture_Button => "Picture", when Rule_Button => "Line", when Read_Button => "Read");

   --  A wider gap after these: the toolbar's groups.
   Ends_Group : constant array (Action) of Boolean :=
     [Markdown_Button | Style_Button | Code_Button | Code_Block_Button | Rule_Button => True,
      others => False];

   --  The menus' items.
   type Item is
     (New_Item, Open_Item, Save_Item, Save_As_Item, Auto_Save_Item, Files_Item, Quit_Item,
      Undo_Item, Redo_Item, Cut_Item, Copy_Item, Paste_Item, Select_All_Item, Find_Item, Replace_Item,
      Bold_Item, Italic_Item, Underline_Item, Strike_Item, Highlight_Item,
      Paragraph_Item, H1_Item, H2_Item, H3_Item, H4_Item, H5_Item, H6_Item,
      Bullets_Item, Numbers_Item, No_List_Item, Indent_Item, Outdent_Item);
   subtype File_Item is Item range New_Item .. Quit_Item;
   subtype Edit_Item is Item range Undo_Item .. Replace_Item;
   subtype Format_Item is Item range Bold_Item .. Highlight_Item;
   subtype Style_Item is Item range Paragraph_Item .. H6_Item;
   subtype List_Item is Item range Bullets_Item .. Outdent_Item;

   --  The items of a menu.
   function First_Of (M : Menu_Button) return Item
   is (case M is when File_Button => File_Item'First, when Edit_Button => Edit_Item'First,
                 when Style_Button => Style_Item'First, when Format_Button => Format_Item'First,
                 when Lists_Button => List_Item'First);
   function Last_Of (M : Menu_Button) return Item
   is (case M is when File_Button => File_Item'Last, when Edit_Button => Edit_Item'Last,
                 when Style_Button => Style_Item'Last, when Format_Button => Format_Item'Last,
                 when Lists_Button => List_Item'Last);
   function In_Menu (I : Item; M : Menu_Button) return Boolean is (I in First_Of (M) .. Last_Of (M));
   --  The menu Left (By -1) or Right (By 1) of M on the toolbar, round.
   Menus : constant array (1 .. 5) of Menu_Button :=
     [File_Button, Edit_Button, Style_Button, Format_Button, Lists_Button];   --  left to right
   function Beside (M : Menu_Button; By : Integer) return Menu_Button is
   begin
      for K in Menus'Range loop
         if Menus (K) = M then
            return Menus ((K - 1 + By) mod Menus'Length + 1);
         end if;
      end loop;
      return M;
   end Beside;
   function Level_Of (I : Style_Item) return Heading_Level
   is (case I is
          when Paragraph_Item => 0, when H1_Item => 1, when H2_Item => 2, when H3_Item => 3,
          when H4_Item => 4, when H5_Item => 5, when H6_Item => 6);
   function Style_Name (Level : Heading_Level) return String
   is (if Level = 0 then "Paragraph" else "Heading" & Heading_Level'Image (Level));

   Menu_Open : Boolean := False;
   Menu      : Menu_Button := File_Button;   --  which one, when one is open
   Lit       : Item := Open_Item;            --  the item the keys or the pointer are on
   Items     : array (Item) of Rect := [others => (0, 0, 0, 0)];
   Menu_Area : Rect := (0, 0, 0, 0);
   Item_Held : Boolean := False;             --  the button went down on an item

   Buttons    : array (Action) of Rect := [others => (0, 0, 0, 0)];
   Held       : Action := File_Button;    --  the button pressed, while it is
   Holding    : Boolean := False;

   --  An action waiting for its key again: unsaved changes would be lost.
   type Waiting is (Nothing_Waits, Leave_Waits, Open_Waits);
   Asked    : Waiting := Nothing_Waits;
   Asked_Row : Natural := 0;

   ---------------------------------------------------------------- files

   function Read_File (Name : String) return String is
      package SIO renames Ada.Streams.Stream_IO;
      F    : SIO.File_Type;
      Size : constant Ada.Directories.File_Size := Ada.Directories.Size (Name);
   begin
      if Long_Long_Integer (Size) > Largest then
         raise Constraint_Error with "the file is larger than 16 MB";
      end if;
      declare
         S : String (1 .. Natural (Size));
      begin
         SIO.Open (F, SIO.In_File, Name);
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
         return S;
      end;
   exception
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         raise;
   end Read_File;

   --  The reason in an exception's message, without the path it often begins with.
   function Reason (E : Ada.Exceptions.Exception_Occurrence) return String is
      Why  : constant String := Ada.Exceptions.Exception_Message (E);
      From : Positive := Why'First;
   begin
      for K in Why'First .. Why'Last - 1 loop
         if Why (K .. K + 1) = ": " then
            From := K + 2;
         end if;
      end loop;
      return (if From <= Why'Last then ": " & Why (From .. Why'Last) else "");
   end Reason;

   --  The book a document is a chapter of, opened when it is another's;
   --  the contents' cursor put on the chapter.
   procedure Sync_Book (Full : String) is
      Root : constant String := Scriptor.Books.Root_Of (Full);
   begin
      if Root /= "" and then (not Scriptor.Books.Is_Open (Bk) or else To_String (Bk.Root) /= Root) then
         Scriptor.Books.Open (Bk, Root);
         Show_Contents := True;
      end if;
      if Scriptor.Books.Is_Open (Bk) then
         declare
            K : constant Natural := Scriptor.Books.Chapter_Index (Bk, Full);
         begin
            if K > 0 then
               Bk.Cursor := K;
            end if;
         end;
      end if;
   end Sync_Book;

   procedure Open_Document (Name : String) is
      Full : constant String := Ada.Directories.Full_Name (Name);
   begin
      --  Only opened over unsaved changes once the user has said to let them go.
      if Length (Path) > 0 and then Modified (B) then
         Scriptor.Recovery.Forget (To_String (Path));
      end if;
      Copy_Kept := False;
      Recover_Box.Open := False;
      if Ada.Directories.Exists (Full) then
         Load (B, Read_File (Full));
         Note_Is := Null_Unbounded_String;
      else
         Load (B, "");
         Note_Is := To_Unbounded_String ("A new document: Ctrl+S makes it");
      end if;
      Path := To_Unbounded_String (Full);
      Title_Shown := To_Unbounded_String (Lector.Tree.Title_Of (Full));
      Set_Folder (P, Ada.Directories.Containing_Directory (Full) & "/");
      Lector.Pictures.Forget_Web;
      Web_Answered := False;
      Web_Box.Open := False;
      Top_Line := 1;
      Left_Px := 0;
      Scroll := 0;
      Follow := True;
      In_Files := False;
      Kept_Version := Version (B);
      Seen_Version := Version (B);
      Reading_Sheet := 0;
      Sync_Book (Full);
      --  Work kept from before, not saved: offered back, when it differs.
      if Scriptor.Recovery.Has (Full) then
         Recovered := To_Unbounded_String (Scriptor.Recovery.Kept (Full));
         if To_String (Recovered) = Scriptor.Buffers.Text (B) then
            Scriptor.Recovery.Forget (Full);
         else
            Lector.Asking.Ask (Recover_Box);   --  the copy is not this text's: kept as it is
         end if;
      end if;
   exception
      when E : others =>
         Note_Is := To_Unbounded_String (Ada.Directories.Simple_Name (Name) & " cannot be opened" & Reason (E));
   end Open_Document;

   --  Written beside the document and then put in its place, so a failed
   --  save leaves the last one whole.
   procedure Save_To (Name : String; Ok : out Boolean) is
      package SIO renames Ada.Streams.Stream_IO;
      Temp : constant String := Name & ".scriptor-saving";
      F    : SIO.File_Type;
      Done : Boolean;
      --  Characters a flash drive's FAT cannot hold in a name.
      function FAT_Refuses return Boolean is
        (for some Ch of Ada.Directories.Simple_Name (Name) => Ch in ':' | '*' | '?' | '"' | '<' | '>' | '|' | '\');
   begin
      Ok := False;
      if Name = "" then
         return;
      end if;
      SIO.Create (F, SIO.Out_File, Temp);
      String'Write (SIO.Stream (F), Scriptor.Buffers.Text (B));
      SIO.Close (F);
      GNAT.OS_Lib.Rename_File (Temp, Name, Done);   --  rename(2): replaces Name at once
      if not Done then
         raise Ada.Directories.Use_Error with "it could not be put in place of the old one";
      end if;
      Mark_Saved (B);
      Ok := True;
      Scriptor.Recovery.Forget (Name);   --  saved: the copy is not needed
      if Name = To_String (Path) then
         Copy_Kept := False;
      end if;
   exception
      when E : others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         if Ada.Directories.Exists (Temp) then
            Ada.Directories.Delete_File (Temp);
         end if;
         Note_Is := To_Unbounded_String
           ("Not saved" & Reason (E)
            & (if FAT_Refuses then " (a flash drive cannot hold : * ? "" < > | \ in a name)" else ""));
   end Save_To;

   --  The document saved where it is.
   procedure Save is
      Name : constant String := To_String (Path);
      Ok   : Boolean;
   begin
      Save_To (Name, Ok);
      if Ok then
         Note_Is := To_Unbounded_String ("Saved " & Ada.Directories.Simple_Name (Name));
         Title_Shown := To_Unbounded_String (Lector.Tree.Title_Of (Name));   --  its heading may have changed
         Lector.Tree.Load (Files, Lector.Tree.Folder_Of (Files));
         Lector.Tree.Reveal (Files, Name);
      end if;
   end Save;

   --  Read the text again when it changed since Libellus last did.
   procedure Read_Again is
      S : constant String := Scriptor.Buffers.Text (B);
   begin
      if Read_At = Version (B) then
         return;
      end if;
      Free (D);
      Free (Text);
      D := new Libellus.Blocks.Document
        (Max_Nodes => Node_Id (2 * S'Length + 2), Max_Lines => Line_Id (S'Length + 1));
      Text := new Libellus.Inlines.Content
        (Libellus.Inlines.Text_Room (S), Libellus.Inlines.Inline_Room (S), D.Max_Nodes,
         Libellus.Inlines.Reference_Room (S), Libellus.Inlines.Label_Room (S),
         Libellus.Inlines.Stack_Room (S));
      Parse (S, D.all);
      Libellus.Inlines.Read (S, D.all, Text.all);
      Source := To_Unbounded_String (S);
      Read_At := Version (B);
      Forget_Layout (P);
   end Read_Again;

   ------------------------------------------------------------ the text

   --  A line as shown: each tab to the next of every Tab_Width columns.
   function Shown (Line : String) return String is
      R      : Unbounded_String;
      Column : Natural := 0;
   begin
      for Ch of Line loop
         if Ch = ASCII.HT then
            loop
               Append (R, ' ');
               Column := Column + 1;
               exit when Column mod Tab_Width = 0;
            end loop;
         else
            Append (R, Ch);
            if Character'Pos (Ch) not in 16#80# .. 16#BF# then
               Column := Column + 1;
            end if;
         end if;
      end loop;
      return To_String (R);
   end Shown;

   --  The text of line N and where its bytes are in the buffer.
   function Line_Text (N : Positive) return String is
      First : constant Natural := Line_First (B, N);
      Last  : constant Natural := Line_Last (B, N);
      All_T : constant String := Scriptor.Buffers.Text (B);
   begin
      return All_T (First + 1 .. Last);
   end Line_Text;

   --  Pixels from the start of line N to a position in it.
   function X_Of (N : Positive; Position : Natural) return Natural is
      L     : constant String := Line_Text (N);
      First : constant Natural := Line_First (B, N);
      Upto  : constant Natural := Natural'Min (Natural'Max (Position, First), First + L'Length) - First;
   begin
      return Mono.Width (Shown (L (L'First .. L'First + Upto - 1)));
   end X_Of;

   --  The position in line N nearest X pixels from its start.
   function Position_At (N : Positive; X : Integer) return Natural is
      L     : constant String := Line_Text (N);
      First : constant Natural := Line_First (B, N);
      Prev  : Natural := 0;   --  bytes
      Prev_X : Natural := 0;
   begin
      for K in L'Range loop
         if K = L'Last or else Character'Pos (L (K + 1)) not in 16#80# .. 16#BF# then
            declare
               Here_X : constant Natural := Mono.Width (Shown (L (L'First .. K)));
            begin
               if X < (Prev_X + Here_X) / 2 then
                  return First + Prev;
               end if;
               Prev := K - L'First + 1;
               Prev_X := Here_X;
            end;
         end if;
      end loop;
      return First + L'Length;
   end Position_At;

   --  Keep the cursor in sight.
   procedure Reveal_Cursor is
      Line : constant Positive := Line_Of (B, Cursor (B));
      X    : constant Natural := X_Of (Line, Cursor (B));
      Room : constant Natural := Natural'Max (1, Edit_Area.Width - Gutter);
      Edge : constant Natural := Mono.Width ("MMMM");
   begin
      if Line < Top_Line then
         Top_Line := Line;
      elsif Line >= Top_Line + Rows_Shown then
         Top_Line := Line - Rows_Shown + 1;
      end if;
      if X < Left_Px then
         Left_Px := Natural'Max (0, X - Edge);
      elsif X + Edge > Left_Px + Room then
         Left_Px := X + Edge - Room;
      end if;
   end Reveal_Cursor;

   procedure Draw_Text (Look : in out Style; Area : Rect) is
      LH     : constant Positive := Mono.Line_Height;
      Lines  : constant Positive := Line_Count (B);
      Digits_Of : constant String := Positive'Image (Lines);
      Sel_F  : constant Natural := Selection_First (B);
      Sel_L  : constant Natural := Selection_Last (B);
      Select_Paint : constant Tabula.Color := (40, 62, 100);
   begin
      Gutter := Mono.Width (Digits_Of) + Gap (Look);
      Rows_Shown := Positive'Max (1, Area.Height / LH);
      if Top_Line > Lines then
         Top_Line := Lines;
      end if;
      C.Set_Clip (Area);
      for Row in 0 .. Rows_Shown loop
         declare
            N : constant Natural := Top_Line + Row;
            Y : constant Integer := Area.Y + Row * LH;
         begin
            exit when N > Lines;
            declare
               Number : constant String := Positive'Image (N);
               First  : constant Natural := Line_First (B, N);
               Last   : constant Natural := Line_Last (B, N);
               X0     : constant Integer := Area.X + Gutter - Left_Px;
            begin
               --  The selection behind the text, past the line's end when the
               --  line ending is selected too.
               if Sel_F /= Sel_L and then Sel_F <= Last + 1 and then Sel_L >= First then
                  declare
                     From_X : constant Natural := X_Of (N, Natural'Max (Sel_F, First));
                     To_X   : constant Natural :=
                       X_Of (N, Natural'Min (Sel_L, Last)) + (if Sel_L > Last then Mono.Width (" ") else 0);
                     R : constant Rect := (Integer'Max (Area.X + Gutter, X0 + From_X), Y,
                                           Natural'Max (0, Integer'Min (Area.X + Area.Width, X0 + To_X)
                                                         - Integer'Max (Area.X + Gutter, X0 + From_X)),
                                           LH);
                  begin
                     if R.Width > 0 then
                        C.Fill (R, Select_Paint);
                     end if;
                  end;
               end if;
               C.Set_Clip ((Area.X + Gutter, Area.Y, Natural'Max (1, Area.Width - Gutter), Area.Height));
               Mono.Draw (C, X0, Y, Shown (Line_Text (N)), Look.Look.Ink);
               C.Set_Clip (Area);
               Mono.Draw (C, Area.X + Gutter - Gap (Look) - Mono.Width (Number (2 .. Number'Last)), Y,
                          Number (2 .. Number'Last),
                          (if N = Line_Of (B, Cursor (B)) then Look.Look.Accent else Look.Look.Line));
               if Blink_On and then not In_Files and then not On_Page and then N = Line_Of (B, Cursor (B)) then
                  declare
                     X : constant Integer := X0 + X_Of (N, Cursor (B));
                  begin
                     if X >= Area.X + Gutter and then X < Area.X + Area.Width then
                        C.Fill ((X, Y, 2 * Look.Unit, LH), Look.Look.Accent);
                     end if;
                  end;
               end if;
            end;
         end;
      end loop;
      C.Set_Clip (C.Bounds);
   end Draw_Text;

   ------------------------------------------------------------- screen

   --  The page laid out for the text as it is now: a key may come
   --  before the screen is drawn again.
   procedure Ensure_Layout is
   begin
      if Page_Area.Width > 0 and then Length (Path) > 0 then
         Read_Again;
         if Laid_Width (P) /= Page_Area.Width then
            Lay_Out (P, To_String (Source), D.all, Text.all, Page_Area.Width);
         end if;
      end if;
   end Ensure_Layout;

   procedure Page_Caret (X, Y : out Integer; H : out Natural) is
      Found : Boolean;
   begin
      Ensure_Layout;
      Caret (P, Cursor (B), X, Y, H, Found);
   end Page_Caret;

   procedure Edited is
   begin
      if On_Page and then Page_Area.Width > 0 then
         --  When the page is next drawn: keys that come together are read
         --  once, not once each.
         Follow := False;
         To_Caret := True;
      else
         Follow := True;
      end if;
      if Edit_Area.Width > 0 then
         Reveal_Cursor;
      end if;
   end Edited;

   ---------------------------------------------------------- reading

   --  The sheet in view: the one read, or the one the page is scrolled to.
   function Current_Sheet return Natural
   is (if Reading then Reading_Sheet else Scroll / Positive'Max (1, Sheet_Step));

   --  The place is kept whenever it changes, so it is there however
   --  Scriptor is closed.
   procedure Keep_Place is
   begin
      if Scriptor.Books.Is_Open (Bk) and then Length (Path) > 0 then
         Scriptor.Books.Remember (Bk, To_String (Path), Current_Sheet);
      end if;
   end Keep_Place;

   procedure Set_Reading (On : Boolean) is
   begin
      if Length (Path) = 0 or else On = Reading then
         return;
      end if;
      if On then
         Reading_Sheet := Current_Sheet;
         Menu_Open := False;
         In_Files := False;
      else
         Follow := False;   --  the page stays where it was read
      end if;
      Reading := On;
      Forget_Layout (P);   --  the Markdown beside the page is not shown while reading
      Keep_Place;
   end Set_Reading;

   --  Open entry K of the book, at Sheet (-2 its last). Unsaved changes
   --  stop it: they are saved first, or let go by closing.
   procedure Open_Chapter (K : Positive; Sheet : Integer := 0) is
   begin
      if Modified (B) then
         Note_Is := To_Unbounded_String ("This chapter has unsaved changes: Ctrl+S saves them first");
         return;
      end if;
      Open_Document (To_String (Bk.Entries (K).Path));
      Bk.Cursor := K;
      Want_Sheet := Sheet;
      Reading_Sheet := Natural'Max (0, Sheet);
      Follow := False;
      Keep_Place;
   end Open_Chapter;

   --  The next sheet, or the next chapter's first; the one before, or the
   --  chapter before's last.
   procedure Turn (Forward : Boolean) is
      Here : constant Natural :=
        (if Scriptor.Books.Is_Open (Bk) then Scriptor.Books.Chapter_Index (Bk, To_String (Path)) else 0);
      Next : Natural;
   begin
      if Forward and then Reading_Sheet + 1 < Sheet_Count then
         Reading_Sheet := Reading_Sheet + 1;
      elsif not Forward and then Reading_Sheet > 0 then
         Reading_Sheet := Reading_Sheet - 1;
      elsif Here > 0 then
         Next := Scriptor.Books.Step_Chapter (Bk, Here, (if Forward then 1 else -1));
         if Next > 0 then
            Open_Chapter (Next, (if Forward then 0 else -2));
            return;
         end if;
         Note_Is := To_Unbounded_String (if Forward then "The end of the book" else "The beginning of the book");
      else
         Note_Is := To_Unbounded_String (if Forward then "The last page" else "The first page");
      end if;
      Keep_Place;
   end Turn;

   --  A chapter on or back (Ctrl+Page Down, Ctrl+Page Up).
   procedure Step_Chapter (Forward : Boolean) is
      Here : constant Natural :=
        (if Scriptor.Books.Is_Open (Bk) then Scriptor.Books.Chapter_Index (Bk, To_String (Path)) else 0);
      Next : constant Natural :=
        (if Here > 0 then Scriptor.Books.Step_Chapter (Bk, Here, (if Forward then 1 else -1)) else 0);
   begin
      if Next > 0 then
         Open_Chapter (Next);
      end if;
   end Step_Chapter;

   --  Set or take away a bookmark where the reader is.
   procedure Mark_Here is
      Added : Boolean;
   begin
      if Scriptor.Books.Is_Open (Bk) and then Length (Path) > 0 then
         Scriptor.Books.Toggle_Mark (Bk, To_String (Path), Current_Sheet, Added);
         Note_Is := To_Unbounded_String
           (if Added then "A bookmark at page" & Positive'Image (Current_Sheet + 1)
            else "The bookmark is taken away");
      end if;
   end Mark_Here;

   --  Row I of the contents: a chapter or bookmark opened, a heading passed.
   procedure Choose_Contents (I : Positive) is
      R : constant Scriptor.Books.Book_Entry := Scriptor.Books.Row (Bk, I);
      K : constant Natural := Scriptor.Books.Chapter_Index (Bk, To_String (R.Path));
   begin
      Bk.Cursor := I;
      if R.Kind = Scriptor.Books.Heading_Entry or else K = 0 then
         return;
      end if;
      if To_String (R.Path) = To_String (Path) then
         Reading_Sheet := R.Sheet;
         Want_Sheet := R.Sheet;
         Follow := False;
         Keep_Place;
         Bk.Cursor := I;
      else
         Open_Chapter (K, R.Sheet);
         Bk.Cursor := I;
      end if;
      In_Files := False;
   end Choose_Contents;

   --  Left and Right on the page: over what it does not show (marks such
   --  as ** and the line ends between paragraphs), to the next place
   --  the cursor is seen to move.
   procedure Page_Step (Forward, Extend : Boolean) is
      X0, Y0, X, Y : Integer;
      H            : Natural;
   begin
      if Has_Selection (B) and then not Extend then
         if Forward then
            Right (B);
         else
            Left (B);
         end if;
         return;
      end if;
      Page_Caret (X0, Y0, H);
      for Step in 1 .. 256 loop
         exit when (if Forward then Cursor (B) = Scriptor.Buffers.Length (B) else Cursor (B) = 0);
         if Forward then
            Right (B, Extend);
         else
            Left (B, Extend);
         end if;
         Page_Caret (X, Y, H);
         exit when X /= X0 or else Y /= Y0;
      end loop;
   end Page_Step;

   --  To the place on the page at X, Y (on the page, from its top).
   procedure Page_Go (X, Y : Integer; Extend : Boolean) is
      Position : Natural;
      Found    : Boolean;
   begin
      Ensure_Layout;
      Position_At (P, X, Y, Position, Found);
      if Found then
         Place (B, Position, Extend);
      elsif Height (P) = 0 or else Y >= Height (P) then
         Text_End (B, Extend);
      end if;
   end Page_Go;

   --  Up or down on the page by about By pixels: to the first line found
   --  past the one the cursor is on, as near Goal_X as it has.
   procedure Page_Vertical (By : Integer; Extend : Boolean) is
      X, Y, Now_X, Now_Y : Integer;
      H, Now_H           : Natural;
      Was                : constant Natural := Cursor (B);
      Anchor_Was         : constant Natural := Anchor (B);
      Step               : Positive;
   begin
      Page_Caret (X, Y, H);
      if Goal_X < 0 then
         Goal_X := X;
      end if;
      Step := Positive'Max (1, H / 4);
      for K in 0 .. 12 loop
         Page_Go (Goal_X, (if By < 0 then Y + By - K * Step else Y + H + By - 1 + K * Step), Extend);
         Page_Caret (Now_X, Now_Y, Now_H);
         exit when (if By < 0 then Now_Y < Y else Now_Y > Y);
         --  Not past it yet: from where it was, a little further.
         Place (B, Anchor_Was);
         Place (B, Was, Extend => Extend);
      end loop;
      if (if By < 0 then Now_Y >= Y else Now_Y <= Y) then
         --  No line there: to the text's start or end.
         if By < 0 then
            Text_Start (B, Extend);
         elsif Extend then
            Text_End (B, Extend);
         else
            Leave_Last_Block (B);
            Text_End (B);
         end if;
      end if;
   end Page_Vertical;

   procedure Page_Backspace is
      First, Last : Natural;
      Found       : Boolean;
   begin
      if Has_Selection (B) then
         Backspace (B);
      elsif At_Block_Start (B) then
         Join_Back (B);
      else
         Ensure_Layout;
         Char_Before (P, Cursor (B), First, Last, Found);
         if Found then
            Remove (B, First - 1, Last);
         else
            Backspace (B);
         end if;
      end if;
   end Page_Backspace;

   procedure Page_Delete is
      First, Last : Natural;
      Found       : Boolean;
   begin
      if Has_Selection (B) then
         Delete (B);
      elsif At_Line_End (B) then
         Join_Forward (B);
      else
         Ensure_Layout;
         Char_After (P, Cursor (B), First, Last, Found);
         if Found then
            Remove (B, First - 1, Last);
            Place (B, First - 1);
         else
            Delete (B);
         end if;
      end if;
   end Page_Delete;

   function Has_Document return Boolean is (Length (Path) > 0);

   function Face (A : Action) return String
   is (case A is
          when File_Button => "File ▾", when Edit_Button => "Edit ▾", when Format_Button => "Format ▾",
          when Lists_Button => "Lists ▾",
          when Style_Button => (if Has_Document then Style_Name (Heading_Of (B)) else "Style") & " ▾",
          when others => Label (A));

   function State (A : Action) return Button_State is
      Here : constant Boolean :=
        Pointer_X >= 0 and then Pointer_Y >= 0 and then Contains (Buttons (A), Pointer_X, Pointer_Y);
      On   : Boolean := False;   --  what the cursor's text already is
   begin
      if A not in File_Button | Markdown_Button and then not Has_Document then
         return Disabled;
      end if;
      case A is
         when File_Button | Edit_Button | Style_Button => On := Menu_Open and then Menu = A;
         when Format_Button =>
            On := (Menu_Open and then Menu = A) or else Inline_Mark (B, Strong) or else Inline_Mark (B, Emphasis)
                  or else Tag_Mark (B, Underline) or else Tag_Mark (B, Strike) or else Tag_Mark (B, Highlight);
         when Lists_Button =>
            On := (Menu_Open and then Menu = A) or else In_List (B, Bullets) or else In_List (B, Numbers);
         when Markdown_Button => On := Show_Markdown;
         when Read_Button => On := Reading;
         when Code_Button => On := Inline_Mark (B, Code);
         when others => null;
      end case;
      return (if (Holding and then Held = A and then Here) or else On then Pressed
              elsif Here then Hovered else Idle);
   end State;

   function Item_Label (I : Item) return String
   is (case I is
          when New_Item => "New…", when Open_Item => "Open…", when Save_Item => "Save",
          when Save_As_Item => "Save as…",
          when Auto_Save_Item => (if Auto_Save then "Stop saving automatically" else "Save automatically"),
          when Files_Item => (if Show_Files then "Hide the files" else "Show the files"),
          when Quit_Item => "Quit",
          when Undo_Item => "Undo", when Redo_Item => "Redo", when Cut_Item => "Cut", when Copy_Item => "Copy",
          when Paste_Item => "Paste", when Select_All_Item => "Select all",
          when Find_Item => "Find…", when Replace_Item => "Replace…",
          when Bold_Item => "Bold", when Italic_Item => "Italic",
          when Underline_Item => "Underline", when Strike_Item => "Strike", when Highlight_Item => "Highlight",
          when Style_Item => Style_Name (Level_Of (I)),
          when Bullets_Item => "Bullets", when Numbers_Item => "Numbers", when No_List_Item => "No list",
          when Indent_Item => "Indent more", when Outdent_Item => "Indent less");

   function Item_Keys (I : Item) return String
   is (case I is
          when New_Item => "Ctrl+N", when Open_Item => "Ctrl+O", when Save_Item => "Ctrl+S",
          when Save_As_Item => "Ctrl+Shift+S",
          when Quit_Item => "Esc",
          when Indent_Item => "Tab", when Outdent_Item => "Shift+Tab",
          when Undo_Item => "Ctrl+Z", when Redo_Item => "Ctrl+Y", when Cut_Item => "Ctrl+X",
          when Copy_Item => "Ctrl+C", when Paste_Item => "Ctrl+V", when Select_All_Item => "Ctrl+A",
          when Find_Item => "Ctrl+F", when Replace_Item => "Ctrl+H",
          when Bold_Item => "Ctrl+B", when Italic_Item => "Ctrl+I", when Underline_Item => "Ctrl+U",
          when others => "");

   function Usable (I : Item) return Boolean
   is (case I is
          when Save_Item => Has_Document and then Modified (B),
          when Save_As_Item => Has_Document,
          when Indent_Item => Has_Document and then Can_Indent (B),
          when Outdent_Item => Has_Document and then Can_Outdent (B),
          when Undo_Item => Has_Document and then Can_Undo (B),
          when Redo_Item => Has_Document and then Can_Redo (B),
          when Cut_Item | Copy_Item => Has_Document and then Has_Selection (B),
          when Paste_Item | Select_All_Item | Find_Item | Replace_Item | Format_Item => Has_Document,
          when Style_Item | Bullets_Item | Numbers_Item | No_List_Item => Has_Document,
          when others => True);

   function Current (I : Item) return Boolean
   is (Has_Document
       and then (case I is
                    when Style_Item => Heading_Of (B) = Level_Of (I),
                    when Bullets_Item => In_List (B, Bullets),
                    when Numbers_Item => In_List (B, Numbers),
                    when No_List_Item => not In_List (B, Bullets) and then not In_List (B, Numbers),
                    when Bold_Item => Inline_Mark (B, Strong),
                    when Italic_Item => Inline_Mark (B, Emphasis),
                    when Underline_Item => Tag_Mark (B, Underline),
                    when Strike_Item => Tag_Mark (B, Strike),
                    when Highlight_Item => Tag_Mark (B, Highlight),
                    when others => False));

   --  The next usable item of the open menu, By (+1 or -1) from Lit, round.
   procedure Move_Lit (By : Integer) is
      First : constant Item := First_Of (Menu);
      Last  : constant Item := Last_Of (Menu);
      I     : Item := Lit;
   begin
      for Tries in 1 .. Item'Pos (Last) - Item'Pos (First) + 1 loop
         if By > 0 then
            I := (if I = Last then First else Item'Succ (I));
         else
            I := (if I = First then Last else Item'Pred (I));
         end if;
         if Usable (I) then
            Lit := I;
            return;
         end if;
      end loop;
   end Move_Lit;

   --  Open M's menu, the keys on its current or first usable item.
   procedure Open_Menu (M : Menu_Button) is
   begin
      Menu_Open := True;
      Menu := M;
      Item_Held := False;
      if M = File_Button then
         Lit := (if Usable (Save_Item) then Save_Item else Open_Item);
      elsif M in Edit_Button | Format_Button then
         Lit := First_Of (M);
         if not Usable (Lit) then
            Move_Lit (1);
         end if;
      else
         Lit := First_Of (M);
         for I in First_Of (M) .. Last_Of (M) loop
            if Current (I) then
               Lit := I;
            end if;
         end loop;
      end if;
   end Open_Menu;

   procedure Show_The_Files is
   begin
      Show_Files := True;
      In_Files := True;
      if Length (Path) > 0 then
         Lector.Tree.Reveal (Files, To_String (Path));
      end if;
   end Show_The_Files;

   procedure Ask_New is
   begin
      Menu_Open := False;
      Address_For := New_Name;
      Address := (others => <>);
      Prompt_Note := Null_Unbounded_String;
   end Ask_New;

   function Home_Folder return String is (Ada.Environment_Variables.Value ("HOME", ""));

   --  What was typed, with "~" for the home folder and a name without a
   --  folder taken to be in the folder the files show.
   function Absolute (Typed : String) return String is
      T : constant String := Ada.Strings.Fixed.Trim (Typed, Ada.Strings.Both);
      E : constant String :=
        (if T = "~" then Home_Folder
         elsif T'Length >= 2 and then T (T'First .. T'First + 1) = "~/" then Home_Folder & T (T'First + 1 .. T'Last)
         else T);
   begin
      return (if E /= "" and then E (E'First) = '/' then E else Lector.Tree.Folder_Of (Files) & "/" & E);
   end Absolute;

   function Is_Folder (Name : String) return Boolean is
     (Ada.Directories.Exists (Name)
      and then Ada.Directories."=" (Ada.Directories.Kind (Name), Ada.Directories.Directory));

   --  A typed place as a document's full name: a folder (one that is
   --  there, or written with "/" at its end) takes Keep_Name, "" when
   --  there is none to keep; ".md" is added when the name has no
   --  extension of Markdown's.
   function Where_Of (Typed, Keep_Name : String) return String is
      A      : constant String := Absolute (Typed);
      Folder : constant Boolean := A (A'Last) = '/' or else Is_Folder (A);
      Last   : Natural := A'Last;
   begin
      while Last > A'First and then A (Last) = '/' loop
         Last := Last - 1;
      end loop;
      if Folder and then Keep_Name = "" then
         return "";
      end if;
      declare
         File : constant String :=
           Ada.Directories.Full_Name (if Folder then A (A'First .. Last) & "/" & Keep_Name else A);
      begin
         return (if Lector.Tree.Is_Markdown (File) then File else File & ".md");
      end;
   end Where_Of;

   --  The drives plugged in (the folders udisks mounts them in), for the
   --  question: "" when there are none.
   function Drives return String is
      User   : constant String := Ada.Environment_Variables.Value ("USER", "");
      Found  : Unbounded_String;
      procedure Look_In (Folder : String) is
         use Ada.Directories;
         S : Search_Type;
         D : Directory_Entry_Type;
      begin
         if User = "" or else not Is_Folder (Folder) then
            return;
         end if;
         Start_Search (S, Folder, "", [Directory => True, others => False]);
         while More_Entries (S) loop
            Get_Next_Entry (S, D);
            if Simple_Name (D) /= "." and then Simple_Name (D) /= ".." then
               Append (Found, (if Length (Found) > 0 then ", " else "") & Simple_Name (D));
            end if;
         end loop;
         End_Search (S);
      exception
         when others => null;
      end Look_In;
   begin
      Look_In ("/run/media/" & User);
      Look_In ("/media/" & User);
      return To_String (Found)
        & (if Length (Found) = 0 then ""
           elsif Is_Folder ("/run/media/" & User) then " in /run/media/" & User else " in /media/" & User);
   end Drives;

   --  Save as: the question, with where the document is now to edit.
   procedure Ask_Save_As is
      Plugged : constant String := Drives;
   begin
      Menu_Open := False;
      if not Has_Document then
         return;
      end if;
      Address_For := Save_As_Name;
      Address := (others => <>);
      Fenestra.Widgets.Insert (Address, To_String (Path));
      Replace_Asked := Null_Unbounded_String;
      Prompt_Note := To_Unbounded_String
        (if Plugged /= "" then "Drives: " & Plugged else "Tab completes a name");
   end Ask_Save_As;

   --  Tab in the question: the name being typed completed as far as the
   --  folder's names agree (folders, and Markdown documents), as a
   --  terminal does; the choices are shown when there are several.
   procedure Complete is
      use Ada.Directories;
      Typed : constant String := To_String (Address.Value);
      A     : constant String := Absolute (Typed);
      Cut   : Natural := 0;
      Count : Natural := 0;
      Same  : Unbounded_String;
      Shown : Unbounded_String;
      Dir   : Boolean := False;
   begin
      if Ada.Strings.Fixed.Trim (Typed, Ada.Strings.Both) = "~" then
         Address := (others => <>);
         Fenestra.Widgets.Insert (Address, Ada.Strings.Fixed.Trim (Typed, Ada.Strings.Both) & "/");
         return;
      end if;
      for K in A'Range loop
         if A (K) = '/' then
            Cut := K;
         end if;
      end loop;
      declare
         Folder : constant String := (if Cut <= A'First then "/" else A (A'First .. Cut - 1));
         Part   : constant String := A (Cut + 1 .. A'Last);
         S      : Search_Type;
         D      : Directory_Entry_Type;
      begin
         if not Is_Folder (Folder) then
            Prompt_Note := To_Unbounded_String ("No folder " & Simple_Name (Folder) & " there");
            return;
         end if;
         Start_Search (S, Folder, "", [Directory => True, Ordinary_File => True, others => False]);
         while More_Entries (S) loop
            Get_Next_Entry (S, D);
            declare
               N      : constant String := Simple_Name (D);
               Is_Dir : constant Boolean := Kind (D) = Directory;
            begin
               if N /= "." and then N /= ".."
                 and then (N (N'First) /= '.' or else (Part /= "" and then Part (Part'First) = '.'))
                 and then (Is_Dir or else Lector.Tree.Is_Markdown (N))
                 and then N'Length >= Part'Length
                 and then N (N'First .. N'First + Part'Length - 1) = Part
               then
                  Count := Count + 1;
                  Dir := Is_Dir;
                  if Count = 1 then
                     Same := To_Unbounded_String (N);
                  else
                     declare
                        Was : constant String := To_String (Same);
                        L   : Natural := 0;
                     begin
                        while L < Was'Length and then L < N'Length
                          and then Was (Was'First + L) = N (N'First + L)
                        loop
                           L := L + 1;
                        end loop;
                        --  Not inside a character: UTF-8 continuation bytes stay whole.
                        while L > 0 and then L < N'Length
                          and then Character'Pos (N (N'First + L)) in 16#80# .. 16#BF#
                        loop
                           L := L - 1;
                        end loop;
                        Same := To_Unbounded_String (Was (Was'First .. Was'First + L - 1));
                     end;
                  end if;
                  if Count <= 8 then
                     Append (Shown, (if Count > 1 then "   " else "") & N & (if Is_Dir then "/" else ""));
                  end if;
               end if;
            end;
         end loop;
         End_Search (S);
         if Count = 0 then
            Prompt_Note := To_Unbounded_String
              ("Nothing in " & Simple_Name (Folder) & " begins with " & (if Part = "" then "that" else Part));
            return;
         end if;
         declare
            More : constant String := To_String (Same) (Part'Length + 1 .. Length (Same));
         begin
            Address := (others => <>);
            Fenestra.Widgets.Insert (Address, Typed & More & (if Count = 1 and then Dir then "/" else ""));
         end;
         if Count > 1 then
            Prompt_Note := Shown & (if Count > 8 then "   and" & Natural'Image (Count - 8) & " more" else "");
         end if;
      end;
   exception
      when others =>
         Prompt_Note := To_Unbounded_String ("That folder cannot be read");
   end Complete;

   --  Save as, to where Typed says. A file there already is replaced only
   --  when Enter is pressed again for it; a missing folder is said, and
   --  the question stays open with what was typed.
   procedure Save_As (Typed : String) is
      Full : constant String := Where_Of (Typed, Ada.Directories.Simple_Name (To_String (Path)));
      Ok   : Boolean;
      procedure Keep_Asking (Why : String) is
      begin
         Address := (others => <>);
         Fenestra.Widgets.Insert (Address, Typed);
         Prompt_Note := To_Unbounded_String (Why);
      end Keep_Asking;
   begin
      if Ada.Strings.Fixed.Trim (Typed, Ada.Strings.Both) = "" then
         Keep_Asking ("Where should it go? A folder, or a file's name");
         return;
      end if;
      if Full = To_String (Path) then
         Address_For := No_Address;
         Save;
         return;
      end if;
      declare
         Folder : constant String := Ada.Directories.Containing_Directory (Full);
      begin
         if not Is_Folder (Folder) then
            Keep_Asking ("No folder " & Ada.Directories.Simple_Name (Folder) & " there: not saved");
            return;
         end if;
         if Ada.Directories.Exists (Full) and then To_String (Replace_Asked) /= Full then
            Keep_Asking (Ada.Directories.Simple_Name (Full) & " is there already: Enter again replaces it");
            Replace_Asked := To_Unbounded_String (Full);
            return;
         end if;
         Address_For := No_Address;
         Replace_Asked := Null_Unbounded_String;
         Save_To (Full, Ok);
         if Ok then
            Scriptor.Recovery.Forget (To_String (Path));   --  the work is saved, elsewhere
            Copy_Kept := False;
            Path := To_Unbounded_String (Full);
            Title_Shown := To_Unbounded_String (Lector.Tree.Title_Of (Full));
            Set_Folder (P, Folder & "/");
            Lector.Tree.Load (Files, Folder);
            Lector.Tree.Reveal (Files, Full);
            Note_Is := To_Unbounded_String ("Saved as " & Ada.Directories.Simple_Name (Full) & " in " & Folder);
         end if;
      end;
   exception
      when E : others =>
         Address_For := No_Address;
         Note_Is := To_Unbounded_String ("Not saved" & Reason (E));
   end Save_As;

   --  A new, empty document named Name in the folder the files show (or
   --  where a path says: "/...", "~/..."), made on the disk at once so it
   --  is in the list. ".md" is added when the name has no extension of
   --  Markdown's. A name already taken opens that document rather than
   --  emptying it.
   procedure Make_New (Typed_Name : String) is
      package SIO renames Ada.Streams.Stream_IO;
      Trimmed : constant String := Ada.Strings.Fixed.Trim (Typed_Name, Ada.Strings.Both);
      Full : constant String := (if Trimmed = "" then "" else Where_Of (Trimmed, ""));
      F : SIO.File_Type;
   begin
      if Trimmed = "" then
         return;
      elsif Full = "" then
         Note_Is := To_Unbounded_String ("That is a folder: give the document a name, such as notes.md");
         return;
      end if;
      if Ada.Directories.Exists (Full) then
         Open_Document (Full);
         Note_Is := To_Unbounded_String (Ada.Directories.Simple_Name (Full) & " was there already: it is opened");
         return;
      end if;
      SIO.Create (F, SIO.Out_File, Full);
      SIO.Close (F);
      Lector.Tree.Load (Files, Lector.Tree.Folder_Of (Files));
      Lector.Tree.Reveal (Files, Ada.Directories.Full_Name (Full));
      Open_Document (Full);
      Note_Is := To_Unbounded_String ("Made " & Ada.Directories.Simple_Name (Full));
   exception
      when E : others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Note_Is := To_Unbounded_String ("Not made" & Reason (E));
   end Make_New;

   --  Leaving, asking first when there are unsaved changes.
   procedure Quit (Leave : in out Boolean) is
   begin
      if Modified (B) and then Asked /= Leave_Waits then
         Asked := Leave_Waits;
      else
         if Modified (B) and then Length (Path) > 0 then
            Scriptor.Recovery.Forget (To_String (Path));   --  the changes let go, as asked
         end if;
         Keep_Place;
         Leave := True;
      end if;
   end Quit;

   --  Each frame: the unsaved work kept (or, with Save automatically, the
   --  document saved) once the changes have been quiet for Quiet_For, and
   --  at least every Kept_Within while they go on.
   procedure Keep_Work (Now : Ada.Calendar.Time := Ada.Calendar.Clock) is
      use type Ada.Calendar.Time;
      Ok  : Boolean;
   begin
      if Length (Path) = 0 or else Recover_Box.Open then
         return;   --  nothing to keep, or the old copy waits for an answer
      end if;
      if Version (B) /= Seen_Version then
         if Kept_Version = Seen_Version then
            Unkept_Since := Now;
         end if;
         Seen_Version := Version (B);
         Changed_At := Now;
      end if;
      if not Modified (B) then
         if Copy_Kept then   --  undone back to what is saved
            Scriptor.Recovery.Forget (To_String (Path));
            Copy_Kept := False;
         end if;
         Kept_Version := Version (B);
         return;
      end if;
      if Kept_Version = Version (B)
        or else (Now - Changed_At < Quiet_For and then Now - Unkept_Since < Kept_Within)
      then
         return;
      end if;
      if Auto_Save and then Now - Changed_At >= Quiet_For then
         Save_To (To_String (Path), Ok);
         if Ok then
            Kept_Version := Version (B);
            return;
         end if;   --  not saved (Save_To says why): kept as a copy instead
      end if;
      Scriptor.Recovery.Keep (To_String (Path), Scriptor.Buffers.Text (B), Ok);
      Kept_Version := Version (B);   --  tried: not again until the next change
      if Ok then
         Copy_Kept := True;
      else
         Note_Is := To_Unbounded_String ("Unsaved work cannot be kept in " & Scriptor.Recovery.State_Folder
                                         & ": save often");
      end if;
   end Keep_Work;

   --  Find, or Find and replace: the bar asks what to look for; a
   --  selection on one line is the first guess.
   procedure Ask_Find (Replace : Boolean) is
      S : constant String := Selected (B);
   begin
      if S'Length in 1 .. 200 and then (for all C of S => C /= ASCII.LF and then C /= ASCII.CR) then
         Looked_For := (others => <>);
         Fenestra.Widgets.Insert (Looked_For, S);
      end if;
      Address_For := Find_Text;
      Replacing := Replace;
      In_Replace := False;
      Menu_Open := False;
      Prompt_Note := Null_Unbounded_String;
   end Ask_Find;

   --  What the find bar says: which match this is, of how many.
   function Find_Says return String is
      Pattern : constant String := To_String (Looked_For.Value);
      Total   : constant Natural := (if Pattern = "" then 0 else Count_Matches (B, Pattern));
      This    : constant Natural := (if Total = 0 then 0 else Match_Number (B, Pattern));
      Keys    : constant String :=
        (if Replacing and then In_Replace then "Enter: replace   Ctrl+Enter: replace all   Tab: find   Esc: done"
         elsif Replacing then "Enter: next   Shift+Enter: back   Tab: replace with   Esc: done"
         else "Enter: next   Shift+Enter: back   Ctrl+H: replace   Esc: done");
      Count   : constant String :=
        (if Pattern = "" then ""
         elsif Total = 0 then "Not found   "
         elsif This > 0
         then Ada.Strings.Fixed.Trim (Natural'Image (This), Ada.Strings.Left) & " of" & Natural'Image (Total) & "   "
         else Ada.Strings.Fixed.Trim (Natural'Image (Total), Ada.Strings.Left) & " found   ");
   begin
      return (if Length (Prompt_Note) > 0 then To_String (Prompt_Note) & "   " else "") & Count & Keys;
   end Find_Says;

   procedure Choose_Item (I : Item; Leave : in out Boolean) is
   begin
      Menu_Open := False;
      if not Usable (I) then
         return;
      end if;
      case I is
         when New_Item => Ask_New;
         when Open_Item => Show_The_Files;
         when Save_Item => Save;
         when Save_As_Item => Ask_Save_As;
         when Auto_Save_Item =>
            Auto_Save := not Auto_Save;
            Scriptor.Recovery.Set_Setting ("autosave", (if Auto_Save then "on" else "off"));
            Note_Is := To_Unbounded_String
              ((if Auto_Save then "Changes are saved a few seconds after you stop typing"
                else "Saved only when you say: unsaved work is still kept against a crash"));
         when Files_Item =>
            Show_Files := not Show_Files;
            In_Files := Show_Files and then not Has_Document;
         when Quit_Item => Quit (Leave);
         when Edit_Item =>
            case Edit_Item (I) is
               when Undo_Item => Undo (B);
               when Redo_Item => Redo (B);
               when Cut_Item =>
                  Set_Clipboard (Selected (B));
                  Cut (B);
               when Copy_Item => Set_Clipboard (Selected (B));
               when Paste_Item => Insert (B, Clipboard);
               when Select_All_Item => Select_All (B);
               when Find_Item => Ask_Find (Replace => False);
               when Replace_Item => Ask_Find (Replace => True);
            end case;
            In_Files := False;
            Edited;
         when Format_Item =>
            case Format_Item (I) is
               when Bold_Item => Toggle_Inline (B, Strong);
               when Italic_Item => Toggle_Inline (B, Emphasis);
               when Underline_Item => Toggle_Tag (B, Underline);
               when Strike_Item => Toggle_Tag (B, Strike);
               when Highlight_Item => Toggle_Tag (B, Highlight);
            end case;
            In_Files := False;
            Edited;
         when Style_Item =>
            Set_Heading (B, Level_Of (I));
            In_Files := False;
            Edited;
         when List_Item =>
            --  The list the line is in, made another kind or none; the
            --  kind it already is stays.
            if not Current (I) then
               case List_Item (I) is
                  when No_List_Item => Remove_List (B);
                  when Bullets_Item => Make_List (B, Bullets);
                  when Numbers_Item => Make_List (B, Numbers);
                  when Indent_Item => Scriptor.Buffers.Indent_Item (B);
                  when Outdent_Item => Scriptor.Buffers.Outdent_Item (B);
               end case;
               In_Files := False;
               Edited;
            end if;
      end case;
   end Choose_Item;

   procedure Act (A : Action) is
   begin
      if State (A) = Disabled then
         return;
      end if;
      case A is
         when Menu_Button =>
            if Menu_Open and then Menu = A then
               Menu_Open := False;
            else
               Open_Menu (A);
            end if;
            return;
         when Read_Button =>
            Set_Reading (not Reading);
            return;
         when Markdown_Button =>
            Show_Markdown := not Show_Markdown;
            On_Page := On_Page or else not Show_Markdown;
            Forget_Layout (P);   --  the page's width changes
            return;
         when Code_Button => Toggle_Inline (B, Code);
         when Quote_Button => Toggle_Quote (B);
         when Code_Block_Button => Toggle_Code_Block (B);
         when Link_Button | Picture_Button =>
            Address_For := (if A = Link_Button then Link_Address else Picture_Address);
            Address := (others => <>);
            return;
         when Rule_Button => Insert_Rule (B);
      end case;
      In_Files := False;
      Edited;
   end Act;

   --  Lay the buttons out in rows across Area's width, from its top;
   --  the height they took.
   function Place_Buttons (Look : in out Style; Area : Rect) return Natural is
      G  : constant Positive := Gap (Look);
      H  : constant Positive := Field_Height (Look);
      X  : Integer := Area.X;
      Y  : Integer := Area.Y;
   begin
      for A in Action loop
         declare
            --  Style is as wide as its widest name, so nothing moves as it changes.
            W : constant Positive :=
              (if A = Style_Button then Button_Width (Look, "Paragraph ▾") else Button_Width (Look, Face (A)));
         begin
            if X + W > Area.X + Area.Width and then X > Area.X then
               X := Area.X;
               Y := Y + H + G / 2;
            end if;
            Buttons (A) := (X, Y, W, H);
            X := X + W + (if Ends_Group (A) then G + G / 4 else G / 3);
         end;
      end loop;
      return Y + H - Area.Y;
   end Place_Buttons;

   function Note return String is
   begin
      if Asked = Leave_Waits then
         return "Unsaved changes: Ctrl+S saves them, Esc again leaves without them";
      elsif Asked = Open_Waits then
         return "Unsaved changes: Ctrl+S saves them, Enter again opens the other document without them";
      elsif Length (Note_Is) > 0 then
         return To_String (Note_Is);
      elsif Length (Path) = 0 then
         return (if Files.Rows.Is_Empty then "No Markdown files here: Ctrl+N makes one"
                 else "Choose a document on the left, or Ctrl+N for a new one");
      elsif In_Files and then Show_Contents and then Scriptor.Books.Is_Open (Bk) then
         return "Up, Down: choose   Enter: open   Tab: back to the page   Ctrl+T: the files";
      elsif In_Files then
         return "Up, Down: choose   Enter: open   Esc: back to the text";
      elsif Reading then
         return "Space, →: next page   ←: back   Tab: contents   Ctrl+D: bookmark   Esc: edit";
      elsif D /= null and then D.Result /= Parsed then
         return "Only the start of the document is shown";
      end if;
      return "Select text, then a button above, to format it   Ctrl+O: the files   Ctrl+R: read   Esc: leave";
   end Note;

   --  Words as a reader counts them: runs of letters and digits, the
   --  Markdown's marks not among them (a task's [x] is not a word).
   function Words_In (S : String) return String is
      Count   : Natural := 0;
      In_Word : Boolean := False;
   begin
      for I in S'Range loop
         if S (I) in 'x' | 'X' and then I > S'First and then I < S'Last
           and then S (I - 1) = '[' and then S (I + 1) = ']'
         then
            In_Word := False;
         elsif S (I) in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' or else Character'Pos (S (I)) >= 16#80# then
            if not In_Word then
               Count := Count + 1;
            end if;
            In_Word := True;
         elsif S (I) /= ''' then
            In_Word := False;
         end if;
      end loop;
      declare
         Image : constant String := Natural'Image (Count);
      begin
         return (if Count = 1 then "1 word" else Image (2 .. Image'Last) & " words");
      end;
   end Words_In;

   --  The open menu, under its button, over whatever is there.
   procedure Draw_Menu (Look : in out Style) is
      G      : constant Positive := Gap (Look);
      H      : constant Positive := Field_Height (Look);
      First  : constant Item := First_Of (Menu);
      Last   : constant Item := Last_Of (Menu);
      Mark   : constant Natural := Look.Regular.Width ("• ");
      Wide   : Natural := Buttons (Menu).Width;
      Y      : Integer;
   begin
      for I in First .. Last loop
         Wide := Natural'Max
           (Wide, Mark + Look.Regular.Width (Item_Label (I)) + 3 * G + Look.Regular.Width (Item_Keys (I)) + G);
      end loop;
      Menu_Area := (Buttons (Menu).X, Buttons (Menu).Y + Buttons (Menu).Height + 2,
                    Wide, (Item'Pos (Last) - Item'Pos (First) + 1) * H + 2 * Look.Unit);
      C.Fill (Menu_Area, Look.Look.Surface);
      C.Frame (Menu_Area, Look.Look.Line, Look.Unit);
      Y := Menu_Area.Y + Look.Unit;
      for I in First .. Last loop
         declare
            Row  : constant Rect := (Menu_Area.X + Look.Unit, Y, Menu_Area.Width - 2 * Look.Unit, H);
            Text : constant Integer := Y + (H - Look.Regular.Line_Height) / 2;
            Ink  : constant Tabula.Color := (if Usable (I) then Look.Look.Ink else Look.Look.Line);
         begin
            Items (I) := Row;
            if I = Lit and then Usable (I) then
               C.Fill (Row, Look.Look.Bar);
               C.Fill (Take_Left (Row, Natural'Min (Row.Width, 3 * Look.Unit)), Look.Look.Accent);
            end if;
            if Current (I) then
               Look.Regular.Draw (C, Row.X + G, Text, "•", Look.Look.Accent);
            end if;
            if Current (I) then
               Look.Bold.Draw (C, Row.X + G + Mark, Text, Item_Label (I), Ink);
            else
               Look.Regular.Draw (C, Row.X + G + Mark, Text, Item_Label (I), Ink);
            end if;
            if Item_Keys (I) /= "" then
               Look.Regular.Draw (C, Row.X + Row.Width - G - Look.Regular.Width (Item_Keys (I)), Text,
                                  Item_Keys (I), Look.Look.Label);
            end if;
            Y := Y + H;
         end;
      end loop;
   end Draw_Menu;

   procedure Screen_Under is
      Look   : constant access Style := Lector.Pages.Look (P);
      Bars   : constant Positive := Bar_Height (Look.all);
      All_Of : constant Rect := C.Bounds;
      G      : constant Positive := Gap (Look.all);
      Side   : constant Natural :=
        (if Show_Files and then All_Of.Width >= 60 * G
         then Natural'Max (14 * G, Natural'Min (All_Of.Width / 5, 22 * G)) else 0);
      Name   : constant String :=
        (if Length (Path) = 0 then "" else To_String (Title_Shown));
      Top    : Natural;   --  where the panels start, under the toolbar
   begin
      C.Clear (Look.Look.Ground);
      if All_Of.Height <= 2 * Bars + 6 * G or else All_Of.Width <= 20 * G then
         return;
      end if;
      Bar (Look.all, C, Take_Top (All_Of, Bars), "SCRIPTOR",
           Name & (if Length (Path) > 0 and then Modified (B) then "  (unsaved)" else ""), Strong => True);
      Top := Bars + G + Place_Buttons (Look.all, (G, Bars + G, All_Of.Width - 2 * G, 1)) + G;
      for A in Action loop
         Button (Look.all, C, Buttons (A), Face (A), State (A));
      end loop;
      declare
         Body_Area : constant Rect := (G, Top, All_Of.Width - 2 * G, All_Of.Height - Bars - G - Top);
         Rest_X    : constant Natural := Body_Area.X + (if Side > 0 then Side + G else 0);
         Rest_W    : constant Natural := Body_Area.X + Body_Area.Width - Rest_X;
         Half      : constant Natural := (Rest_W - 2 * G) / 2;
         Inside    : Rect;
      begin
         Files_Area := (0, 0, 0, 0);
         if Side > 0 and then Show_Contents and then Scriptor.Books.Is_Open (Bk) then
            Panel (Look.all, C, (Body_Area.X, Body_Area.Y, Side, Body_Area.Height),
                   "CONTENTS: " & To_String (Bk.Title), Inside, Focused => In_Files);
            if Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 then
               Scriptor.Books.Draw (Bk, Look.all, C, Inside, To_String (Path), In_Files);
               Files_Area := Inside;
            end if;
         elsif Side > 0 then
            declare
               Where : constant String := Ada.Directories.Simple_Name (Lector.Tree.Folder_Of (Files));
            begin
               Panel (Look.all, C, (Body_Area.X, Body_Area.Y, Side, Body_Area.Height),
                      "FILES IN " & (if Where = "" then "/" else Where), Inside, Focused => In_Files);
               if Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 then
                  Lector.Tree.Draw (Files, Look.all, C, Inside, To_String (Path), In_Files);
                  Files_Area := Inside;
               end if;
            end;
         end if;

         --  The Markdown, when it is shown.
         Edit_Area := (0, 0, 0, 0);
         if Show_Markdown and then not Reading then
            Panel (Look.all, C, (Rest_X, Body_Area.Y, Half, Body_Area.Height), "MARKDOWN", Inside,
                   Focused => not In_Files and then not On_Page and then Length (Path) > 0);
            if Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 and then Length (Path) > 0 then
               Edit_Area := Inside;
               Draw_Text (Look.all, Inside);
            end if;
         end if;

         --  The page: US Letter sheets, 8.5 by 11 inches with an inch of
         --  margin, as large as at 96 dots an inch, smaller when the panel
         --  is, on the panel as on a desk.
         declare
            Page_X : constant Natural := (if Show_Markdown and then not Reading then Rest_X + Half + G else Rest_X);
            Bar_W  : constant Positive := G;
            Area   : constant Rect :=
              (Page_X, Body_Area.Y, Body_Area.X + Body_Area.Width - Page_X - Bar_W - G / 2, Body_Area.Height);
         begin
            Panel (Look.all, C, Area, (if Reading then "READING" else "PAGE"), Inside,
                   Focused => On_Page and then not In_Files and then Length (Path) > 0);
            Page_Area := (0, 0, 0, 0);
            Desk_Area := (0, 0, 0, 0);
            if Length (Path) > 0 and then Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 then
               Read_Again;
               declare
                  Desk    : constant Positive := 2 * G;   --  around and between the sheets
                  Full_W  : constant Positive := 816 * Font_Pixels / 16;
                  Sheet_W : constant Positive :=
                    Positive'Max (1, Integer'Min (Full_W, Inside.Width - 2 * Desk));
                  Sheet_H : constant Positive := Sheet_W * 110 / 85;
                  Margin  : constant Natural := Sheet_W * 10 / 85;
                  Sheet_X : constant Integer := Inside.X + Integer'Max (0, (Inside.Width - Sheet_W) / 2);
                  Step    : constant Positive := Sheet_H + Desk;
                  --  Lector keeps two gaps beside its text and one above
                  --  it; the column is widened by them, to stay an inch in.
                  Column  : constant Positive := Positive'Max (1, Sheet_W - 2 * Margin) + 4 * G;
                  Saved   : constant Rect := C.Clip;
               begin
                  Page_Area := (Sheet_X + Margin - 2 * G, Inside.Y, Column, Inside.Height);
                  Desk_Area := Inside;
                  Set_Sheets (P, Top => Desk + Integer'Max (0, Margin - G),
                              Text_Height => Natural'Max (1, Sheet_H - 2 * Margin + G), Step => Step);
                  if Laid_Width (P) /= Page_Area.Width then
                     Lay_Out (P, To_String (Source), D.all, Text.all, Page_Area.Width);
                  end if;
                  Page_Shown := Inside.Height;
                  Sheet_Step := Step;
                  Sheet_Count := Sheets (P);
                  if Want_Sheet /= -1 then
                     Reading_Sheet :=
                       (if Want_Sheet = -2 then Sheet_Count - 1 else Natural'Min (Want_Sheet, Sheet_Count - 1));
                     Scroll := Reading_Sheet * Step;
                     Want_Sheet := -1;
                     Follow := False;
                  end if;
                  if Reading then
                     --  A sheet at a time, its top at the top.
                     Follow := False;
                     To_Caret := False;
                     Reading_Sheet := Natural'Min (Reading_Sheet, Sheet_Count - 1);
                     Scroll := Reading_Sheet * Step;
                  end if;
                  if Follow then
                     --  As far down the page as the cursor is down the text.
                     Scroll := Natural
                       (Long_Long_Integer (Natural'Max (0, Height (P) - Page_Shown))
                        * Long_Long_Integer (Line_Of (B, Cursor (B)) - 1)
                        / Long_Long_Integer (Positive'Max (1, Line_Count (B) - 1)));
                  end if;
                  if To_Caret then
                     To_Caret := False;
                     declare
                        X, Y  : Integer;
                        H     : Natural;
                        Found : Boolean;
                     begin
                        Caret (P, Cursor (B), X, Y, H, Found);
                        if Y < Scroll then
                           Scroll := Natural'Max (0, Y - H);
                        elsif Y + H > Scroll + Page_Shown then
                           Scroll := Y + 2 * H - Page_Shown;
                        end if;
                     end;
                  end if;
                  if not Reading then
                     Scroll := Natural'Min (Scroll, Natural'Max (0, Height (P) - Page_Shown));
                  end if;
                  --  The sheets, behind the text, each with a shadow.
                  C.Set_Clip (Intersection (Saved, Inside));
                  for K in 0 .. Sheets (P) - 1 loop
                     declare
                        Y : constant Integer := Inside.Y + Desk + K * Step - Scroll;
                        --  X, Top .. Bottom - 1, cut to the panel: Rect holds no negative place.
                        procedure Fill (X, Top, Bottom : Integer; Paint : Tabula.Color) is
                           T : constant Integer := Integer'Max (Top, Inside.Y);
                           U : constant Integer := Integer'Min (Bottom, Inside.Y + Inside.Height);
                        begin
                           if U > T then
                              C.Fill ((X, T, Sheet_W, U - T), Paint);
                           end if;
                        end Fill;
                     begin
                        Fill (Sheet_X + 3, Y + 3, Y + 3 + Sheet_H, Look.Look.Ground);
                        Fill (Sheet_X, Y, Y + Sheet_H, Tabula.Paper.Surface);
                     end;
                  end loop;
                  C.Set_Clip (Saved);
               end;
               Draw_Editing (P, C, Page_Area, Scroll, Selection_First (B), Selection_Last (B), Cursor (B),
                             Cursor_Shown => Blink_On and then On_Page and then not In_Files and then not Reading);
               Scrollbar (Look.all, C, (Area.X + Area.Width + G / 2, Body_Area.Y, Bar_W, Body_Area.Height),
                          Height (P), Page_Shown, Scroll);
            end if;
         end;
      end;
      Menu_Area := (0, 0, 0, 0);
      if Menu_Open then
         Draw_Menu (Look.all);
      end if;
      if Address_For = Find_Text then
         declare
            Ask  : constant String := (if Replacing then "REPLACE" else "FIND");
            Row  : constant Rect := (0, All_Of.Height - Bars, All_Of.Width, Bars);
            Lead : constant Natural := Look.Bold.Width ("REPLACE") + 3 * G;
            Says : constant String := Find_Says;
            Room : constant Integer := All_Of.Width - Look.Regular.Width (Says) - 5 * G - Lead;
            Each : constant Natural :=
              Natural'Max (1, (if Replacing then Integer'Max (All_Of.Width / 6, Room / 2)
                               else Integer'Max (All_Of.Width / 4, Integer'Min (All_Of.Width / 2, Room))));
         begin
            Bar (Look.all, C, Row, Ask, Says);
            Field (Look.all, C, (Lead, Row.Y + 2, Each, Bars - 4), Looked_For,
                   Focused => not (Replacing and then In_Replace), Hint => "what to find");
            if Replacing then
               Field (Look.all, C, (Lead + Each + G, Row.Y + 2, Each, Bars - 4), Put_Instead,
                      Focused => In_Replace, Hint => "what to put in its place");
            end if;
         end;
         return;
      end if;
      if Address_For /= No_Address then
         declare
            Ask   : constant String :=
              (case Address_For is
                  when Link_Address => "LINK TO", when Picture_Address => "PICTURE FROM",
                  when Save_As_Name => "SAVE AS", when others => "NEW DOCUMENT");
            Row   : constant Rect := (0, All_Of.Height - Bars, All_Of.Width, Bars);
            Lead  : constant Natural := Look.Bold.Width (Ask) + 3 * G;
            Says  : constant String :=
              (if Length (Prompt_Note) > 0 then To_String (Prompt_Note)
               elsif Address_For = Save_As_Name
               then "Enter: save it there   Tab: complete   Ctrl+Backspace: a folder up   Esc: no"
               elsif Address_For /= New_Name then "Enter: put it in   Esc: no"
               elsif Modified (B) then "Unsaved changes are lost: Ctrl+S keeps them   Enter: make it   Esc: no"
               else "Enter: make it   Tab: complete   Esc: no");
            --  The field gives way to what the bar says, down to a third of the width.
            Room  : constant Integer := All_Of.Width - Look.Regular.Width (Says) - 4 * G - Lead;
            Wide  : constant Natural :=
              Natural'Max (1, Integer'Max (All_Of.Width / 3 - Lead, Integer'Min (All_Of.Width * 2 / 3 - Lead, Room)));
         begin
            Bar (Look.all, C, Row, Ask, Says);
            Field (Look.all, C, (Lead, Row.Y + 2, Wide, Bars - 4),
                   Address, Focused => True,
                   Hint => (case Address_For is
                               when Link_Address => "an address: https://... or another document",
                               when Picture_Address => "where the picture is: a file or an address",
                               when Save_As_Name => "a folder, or a file's name: ~/notes.md, /run/media/...",
                               when others => "its name, such as notes.md, in "
                                              & Ada.Directories.Simple_Name (Lector.Tree.Folder_Of (Files))));
         end;
         return;
      end if;
      Bar (Look.all, C, (0, All_Of.Height - Bars, All_Of.Width, Bars), Note,
           (if Length (Path) = 0 then ""
            elsif Reading
            then (if Scriptor.Books.Is_Open (Bk) and then Scriptor.Books.Chapter_Index (Bk, To_String (Path)) > 0
                  then To_String (Bk.Entries (Scriptor.Books.Chapter_Index (Bk, To_String (Path))).Title) & "   "
                  else "")
                 & "Page" & Positive'Image (Reading_Sheet + 1) & " of" & Positive'Image (Sheet_Count)
                 & (if Scriptor.Books.Is_Marked (Bk, To_String (Path), Reading_Sheet) then "   Bookmarked" else "")
            elsif Show_Markdown and then not On_Page
            then "Line" & Positive'Image (Line_Of (B, Cursor (B)))
                 & ", column" & Natural'Image (Column_Of (B, Cursor (B)) + 1)
            else Words_In (Scriptor.Buffers.Text (B))));
   end Screen_Under;

   function Web_Question return String is
      N : constant Natural := Lector.Pictures.Web_Asked;
   begin
      return "This document shows" & (if N = 1 then " a picture" else Natural'Image (N) & " pictures")
        & " from the web. Fetching " & (if N = 1 then "it" else "them") & " lets the sites "
        & (if N = 1 then "it is" else "they are") & " on see your address and when you read this."
        & " Fetch " & (if N = 1 then "it" else "them") & " for this document?";
   end Web_Question;

   --  The screen, and over it the question about pictures on the web.
   procedure Screen is
   begin
      Screen_Under;
      if not Web_Answered and then Lector.Pictures.Web_Asked > 0 and then not Web_Box.Open then
         Lector.Asking.Ask (Web_Box);
      end if;
      Lector.Asking.Draw (Web_Box, Look (P).all, C, "PICTURES ON THE WEB", Web_Question, "Fetch pictures", "Not now");
      Lector.Asking.Draw
        (Recover_Box, Look (P).all, C, "UNSAVED WORK",
         "Scriptor was closed before the last changes to "
         & (if Length (Path) = 0 then "the document" else Ada.Directories.Simple_Name (To_String (Path)))
         & " were saved, and kept them. Restore them? They come back as one change, so Undo returns to the"
         & " saved document. Not now keeps them until this document is changed.",
         "Restore the changes", "Not now");
   end Screen;

   ------------------------------------------------------------- keys

   procedure Choose (I : Positive) is
      R : constant Lector.Tree.Row := Files.Rows (I);
   begin
      case R.Kind is
         when Lector.Tree.Parent_Row =>
            Lector.Tree.Load (Files, Ada.Directories.Containing_Directory (R.Path), Open_Too => R.Path);
         when Lector.Tree.Folder_Row =>
            Lector.Tree.Toggle (Files, I);
            Files.Cursor := I;
            --  A .mdeb book: its contents.md (else its metadata) shown as it opens, and
            --  the side panel becomes its contents (Ctrl+T: the files).
            if not R.Open and then not Modified (B) and then Scriptor.Books.Root_Of (R.Path) = R.Path then
               Open_Document (R.Path & (if Ada.Directories.Exists (R.Path & "/contents.md")
                                        then "/contents.md" else "/metadata.md"));
            end if;
         when Lector.Tree.File_Row =>
            Files.Cursor := I;
            if R.Path = To_String (Path) then
               In_Files := False;
            elsif Modified (B) and then not (Asked = Open_Waits and then Asked_Row = I) then
               Asked := Open_Waits;
               Asked_Row := I;
               return;
            else
               Open_Document (R.Path);
            end if;
      end case;
      Asked := Nothing_Waits;
   end Choose;

   --  The pointer's look where it is: the text beam over text one can
   --  click into, the arrow elsewhere (a menu over the text is not text).
   function Pointer_Look return Pointer_Shape is
     (if Pointer_X < 0
         or else Address_For /= No_Address
         or else (Menu_Open and then Contains (Menu_Area, Pointer_X, Pointer_Y))
         or else (for some A in Action => Contains (Buttons (A), Pointer_X, Pointer_Y))
      then Arrow
      elsif (Desk_Area.Width > 0 and then Contains (Desk_Area, Pointer_X, Pointer_Y))
         or else (Edit_Area.Width > 0 and then Contains (Edit_Area, Pointer_X, Pointer_Y))
      then Text_Beam
      else Arrow);

   --  X on the screen as a place across the page's text column: a click
   --  in a sheet's margin, or beside the sheet, goes to the nearest text.
   function On_Column (X : Integer) return Integer
   is (Integer'Max (0, Integer'Min (Page_Area.Width - 1, X - Page_Area.X)));

   --  The question whether web pictures may be fetched, while it is shown:
   --  it takes every event.
   procedure Web_Box_Event (E : Event; Leave : in out Boolean) is
      Said : Lector.Asking.Answer;
   begin
      Lector.Asking.Handle (Web_Box, E, Said);
      case Said is
         when Lector.Asking.Yes =>
            Lector.Pictures.Allow_Web (True);
            Web_Answered := True;
            Forget_Layout (P);
         when Lector.Asking.No =>
            Web_Answered := True;
         when Lector.Asking.None =>
            if E.Kind = Close then
               Quit (Leave);
            end if;
      end case;
   end Web_Box_Event;

   --  A key or a click clears the note, and the question waiting, unless it
   --  answers it (Esc to leave, Enter to open).
   procedure Forget_Question (E : Event) is
   begin
      if E.Kind in Key_Press | Typed | Button_Down then
         Note_Is := Null_Unbounded_String;
         if Asked /= Nothing_Waits
           and then not (E.Kind = Key_Press
                         and then ((Asked = Leave_Waits and then E.Pressed = Escape)
                                   or else (Asked = Open_Waits and then E.Pressed = Enter)))
         then
            Asked := Nothing_Waits;
         end if;
      end if;
   end Forget_Question;

   --  A key while the find bar is open.
   procedure Find_Event (E : Event) is
      Second  : constant Boolean := Replacing and then In_Replace;   --  the keys go to Put_Instead
      Found   : Boolean;
      Changed : Boolean := False;   --  what is looked for: look again from the selection's start

      --  An editing key in field F.
      procedure Edit (F : in out Fenestra.Widgets.Text_Input) is
      begin
         if E.Kind = Typed then
            Fenestra.Widgets.Insert (F, To_String (E.Text));
            Changed := True;
         elsif E.Kind /= Key_Press then
            null;
         elsif E.Ctrl and then E.Letter = 'v' then
            Fenestra.Widgets.Insert (F, Clipboard);
            Changed := True;
         else
            case E.Pressed is
               when Backspace =>
                  Fenestra.Widgets.Backspace (F);
                  Changed := True;
               when Delete =>
                  Fenestra.Widgets.Delete (F);
                  Changed := True;
               when Left => Fenestra.Widgets.Move_Left (F);
               when Right => Fenestra.Widgets.Move_Right (F);
               when Home => Fenestra.Widgets.Home (F);
               when End_Key => Fenestra.Widgets.End_Of_Line (F);
               when others => null;
            end case;
         end if;
      end Edit;
   begin
      Prompt_Note := Null_Unbounded_String;
      if E.Kind = Typed and then Second then
         Edit (Put_Instead);
         Changed := False;   --  what replaces does not move the search
      elsif E.Kind = Typed then
         Edit (Looked_For);
      elsif E.Kind /= Key_Press then
         null;
      elsif E.Ctrl and then E.Letter = 's' then
         Save;   --  the bar stays open
      elsif E.Ctrl and then E.Letter = 'h' then
         Replacing := True;
         In_Replace := True;
      elsif E.Ctrl and then E.Letter = 'f' then
         Replacing := False;
         In_Replace := False;
      elsif E.Kind = Key_Press and then E.Pressed = Escape then
         Address_For := No_Address;
      elsif E.Kind = Key_Press and then E.Pressed = Tab then
         if Replacing then
            In_Replace := not In_Replace;
         end if;
      elsif E.Kind = Key_Press and then E.Pressed = Enter then
         declare
            Pattern : constant String := To_String (Looked_For.Value);
            By      : constant String := To_String (Put_Instead.Value);
            N       : Natural;
         begin
            if Pattern = "" then
               null;
            elsif Second and then E.Ctrl then
               Replace_All (B, Pattern, By, N);
               Prompt_Note := To_Unbounded_String
                 ((if N = 0 then "Nothing replaced" elsif N = 1 then "Replaced 1"
                   else "Replaced" & Natural'Image (N)));
               Edited;
            elsif Second then
               Replace_Found (B, Pattern, By, Found);
               Edited;
            else
               Find_Next (B, Pattern, E.Shift, Found);
               Edited;
            end if;
         end;
      elsif Second then
         Edit (Put_Instead);
         Changed := False;   --  what replaces does not move the search
      else
         Edit (Looked_For);
      end if;
      if Changed and then Length (Looked_For.Value) > 0 then
         Find (B, To_String (Looked_For.Value), Selection_First (B), False, Found);
         Edited;
      end if;
   end Find_Event;

   --  A key while the address line is open (a link, a picture or a new
   --  file's name): edited there, and Enter does what it was opened for.
   procedure Address_Event (E : Event) is
      Naming : constant Boolean := Address_For in New_Name | Save_As_Name;
   begin
      if not (E.Kind = Key_Press and then E.Pressed = Enter) then
         Prompt_Note := Null_Unbounded_String;
         Replace_Asked := Null_Unbounded_String;
      end if;
      if E.Kind = Key_Press and then E.Pressed = Tab and then Naming then
         Complete;
      elsif E.Kind = Key_Press and then E.Pressed = Backspace and then E.Ctrl and then Naming then
         --  The last part of a path at once: a name, or a folder and its "/".
         declare
            V    : constant String := To_String (Address.Value);
            Last : Natural := V'Last;
         begin
            if Last >= V'First and then V (Last) = '/' then
               Last := Last - 1;
            end if;
            while Last >= V'First and then V (Last) /= '/' loop
               Last := Last - 1;
            end loop;
            Address := (others => <>);
            Fenestra.Widgets.Insert (Address, V (V'First .. Last));
         end;
      elsif E.Kind = Typed then
         Fenestra.Widgets.Insert (Address, To_String (E.Text));
      elsif E.Ctrl and then E.Letter = 'v' then
         Fenestra.Widgets.Insert (Address, Clipboard);
      elsif E.Ctrl and then E.Letter = 's' and then Address_For = New_Name then
         Save;
      else
         case E.Pressed is
            when Escape => Address_For := No_Address;
            when Enter =>
               declare
                  Where : constant String := Fenestra.Widgets.Take (Address);
               begin
                  if Address_For = New_Name then
                     Address_For := No_Address;
                     Make_New (Where);
                     return;
                  elsif Address_For = Save_As_Name then
                     Save_As (Where);
                     return;
                  elsif Where /= "" then
                     if Address_For = Link_Address then
                        Insert_Link (B, Where);
                     else
                        Insert_Picture (B, Where);
                     end if;
                     Edited;
                  end if;
                  Address_For := No_Address;
               end;
            when Backspace => Fenestra.Widgets.Backspace (Address);
            when Delete => Fenestra.Widgets.Delete (Address);
            when Left => Fenestra.Widgets.Move_Left (Address);
            when Right => Fenestra.Widgets.Move_Right (Address);
            when Home => Fenestra.Widgets.Home (Address);
            when End_Key => Fenestra.Widgets.End_Of_Line (Address);
            when others => null;
         end case;
      end if;
   end Address_Event;

   --  An event while a menu is open. Done when the menu took it; otherwise
   --  the menu may close, and the event goes on as usual.
   procedure Menu_Event (E : Event; Leave : in out Boolean; Done : out Boolean) is
   begin
      Done := False;
      case E.Kind is
         when Pointer_Moved =>
            for I in Item loop
               if Contains (Menu_Area, E.X, E.Y) and then Contains (Items (I), E.X, E.Y) and then Usable (I)
                 and then In_Menu (I, Menu)
               then
                  Lit := I;
               end if;
            end loop;
         when Button_Down =>
            if Contains (Menu_Area, E.X, E.Y) then
               Item_Held := True;
               Done := True; return;
            elsif not (for some A in Action => Contains (Buttons (A), E.X, E.Y)) then
               Menu_Open := False;   --  a click away closes it, and does nothing else
               Done := True; return;
            elsif not Contains (Buttons (Menu), E.X, E.Y) then
               Menu_Open := False;   --  another button: it does what it does
            end if;
         when Button_Up =>
            if Item_Held then
               Item_Held := False;
               for I in Item loop
                  if Contains (Menu_Area, E.X, E.Y) and then Contains (Items (I), E.X, E.Y)
                    and then In_Menu (I, Menu)
                  then
                     Choose_Item (I, Leave);
                  end if;
               end loop;
               Done := True; return;
            end if;
         when Key_Press =>
            if not E.Ctrl then
               case E.Pressed is
                  when Up => Move_Lit (-1); Done := True; return;
                  when Down => Move_Lit (1); Done := True; return;
                  when Enter => Choose_Item (Lit, Leave); Done := True; return;
                  when Escape => Menu_Open := False; Done := True; return;
                  when Left | Right =>
                     declare
                        Next : Menu_Button := Beside (Menu, (if E.Pressed = Right then 1 else -1));
                     begin
                        for Tries in Menus'Range loop   --  no document: only File
                           exit when State (Next) /= Disabled;
                           Next := Beside (Next, (if E.Pressed = Right then 1 else -1));
                        end loop;
                        if State (Next) /= Disabled then
                           Open_Menu (Next);
                        end if;
                     end;
                     Done := True; return;
                  when others => null;
               end case;
            end if;
            Menu_Open := False;   --  any other key closes it and is done as usual
         when Typed => Done := True; return;    --  nothing is typed under an open menu
         when Wheel => Menu_Open := False;
         when others => null;
      end case;
   end Menu_Event;

   --  The pointer moved: a selection follows it while the button is held.
   procedure Pointer_Event (E : Event) is
   begin
      Pointer_X := E.X;
      Pointer_Y := E.Y;
      if Page_Drag and then Page_Area.Width > 0 then
         Page_Go (On_Column (E.X), E.Y - Page_Area.Y + Scroll, Extend => True);
         Edited;
      end if;
      if Dragging and then Edit_Area.Width > 0 then
         declare
            Row : constant Integer := (E.Y - Edit_Area.Y) / Mono.Line_Height;
            N   : constant Positive :=
              Positive'Max (1, Positive'Min (Line_Count (B), Top_Line + Integer'Max (0, Row)));
         begin
            Place (B, Position_At (N, E.X - Edit_Area.X - Gutter + Left_Px), Extend => True);
            Edited;
         end;
      end if;
   end Pointer_Event;

   --  A button pressed: on a toolbar button (done when let go over it),
   --  in the files, on the page (a checkbox ticks) or in the Markdown.
   procedure Button_Down_Event (E : Event) is
   begin
      for A in Action loop
         if Contains (Buttons (A), E.X, E.Y) then
            Held := A;
            Holding := True;
            return;   --  done when the button is let go over it
         end if;
      end loop;
      if Files_Area.Width > 0 and then Contains (Files_Area, E.X, E.Y)
        and then Show_Contents and then Scriptor.Books.Is_Open (Bk)
      then
         In_Files := True;
         declare
            I : constant Natural := Scriptor.Books.Row_At (Bk, Look (P).all, Files_Area, E.X, E.Y);
         begin
            if I > 0 then
               Choose_Contents (I);
            end if;
         end;
      elsif Reading and then Desk_Area.Width > 0 and then Contains (Desk_Area, E.X, E.Y) then
         In_Files := False;   --  a click on the page reads on; nothing moves
      elsif Files_Area.Width > 0 and then Contains (Files_Area, E.X, E.Y) then
         In_Files := True;
         declare
            I : constant Natural := Lector.Tree.Row_At (Files, Look (P).all, Files_Area, E.X, E.Y);
         begin
            if I > 0 then
               Choose (I);
            end if;
         end;
      elsif Desk_Area.Width > 0 and then Contains (Desk_Area, E.X, E.Y) then
         In_Files := False;
         On_Page := True;
         Goal_X := -1;
         declare
            First, Last   : Natural;
            Checked, Is_Task, Tick : Boolean;
         begin
            Ensure_Layout;
            Checkbox_At (P, On_Column (E.X), E.Y - Page_Area.Y + Scroll, First, Last, Checked, Is_Task, Tick);
            if Tick then
               --  A checkbox is ticked or not by writing its tag (or a task
               --  item's marker) again: one edit, undone as one.
               Place (B, First - 1);
               Place (B, Last, Extend => True);
               if Is_Task then
                  Insert (B, (if Checked then "[ ]" else "[x]"));
               else
                  Insert (B, (if Checked then "<input type=""checkbox"" disabled>"
                              else "<input type=""checkbox"" checked disabled>"));
               end if;
            else
               Page_Go (On_Column (E.X), E.Y - Page_Area.Y + Scroll, Extend => False);
               Page_Drag := True;
            end if;
         end;
         Edited;
      elsif Edit_Area.Width > 0 and then Contains (Edit_Area, E.X, E.Y) then
         In_Files := False;
         On_Page := False;
         declare
            N : constant Positive :=
              Positive'Min (Line_Count (B), Top_Line + (E.Y - Edit_Area.Y) / Mono.Line_Height);
         begin
            Place (B, Position_At (N, E.X - Edit_Area.X - Gutter + Left_Px));
            Dragging := True;
            Edited;
         end;
      end if;
   end Button_Down_Event;

   --  A key pressed in the document: the menus' keys, moving and editing.
   procedure Key_Event (E : Event; Editing : Boolean; Leave : in out Boolean) is
      Book_Open : constant Boolean := Scriptor.Books.Is_Open (Bk);
   begin
      --  The reader's keys, in either mode.
      if E.Ctrl and then E.Letter = 'r' then
         Set_Reading (not Reading);
         return;
      elsif E.Ctrl and then E.Letter = 't' and then Book_Open then
         Show_Contents := not Show_Contents;
         Show_Files := True;
         In_Files := True;
         return;
      elsif E.Ctrl and then E.Letter = 'd' and then Book_Open then
         Mark_Here;
         return;
      elsif E.Ctrl and then E.Pressed in Page_Up | Page_Down and then Book_Open then
         Step_Chapter (Forward => E.Pressed = Page_Down);
         return;
      elsif Reading and then E.Pressed = Tab then
         --  Tab goes between the page and the side panel.
         In_Files := not In_Files;
         Show_Files := True;
         return;
      end if;
      if In_Files and then Show_Contents and then Book_Open and then not E.Ctrl and then not E.Alt then
         case E.Pressed is
            when Up        => Scriptor.Books.Move (Bk, -1);
            when Down      => Scriptor.Books.Move (Bk, 1);
            when Page_Up   => Scriptor.Books.Move (Bk, -10);
            when Page_Down => Scriptor.Books.Move (Bk, 10);
            when Home      => Scriptor.Books.Move (Bk, Integer'First / 2);
            when End_Key   => Scriptor.Books.Move (Bk, Integer'Last / 2);
            when Enter | Right =>
               if Bk.Cursor > 0 then
                  Choose_Contents (Bk.Cursor);
               end if;
            when Tab | Escape => In_Files := False;
            when others => null;
         end case;
         return;
      end if;
      if Reading and then not In_Files and then not E.Ctrl and then not E.Alt then
         case E.Pressed is
            when Right | Down | Page_Down | Enter => Turn (Forward => True);
            when Left | Up | Page_Up | Backspace  => Turn (Forward => False);
            when Home =>
               Reading_Sheet := 0;
               Keep_Place;
            when End_Key =>
               Reading_Sheet := Sheet_Count - 1;
               Keep_Place;
            when Escape => Set_Reading (False);
            when others => null;
         end case;
         return;
      end if;
      if E.Alt and then E.Letter = 'f' then
         Open_Menu (File_Button);
      elsif E.Ctrl and then E.Letter = 'o' then
         Show_The_Files;
      elsif E.Ctrl and then E.Letter = 'n' then
         Ask_New;
      elsif E.Ctrl and then E.Shift and then E.Letter = 's' then
         Ask_Save_As;
         Asked := Nothing_Waits;
      elsif E.Ctrl and then E.Letter = 's' then
         Save;
         Asked := Nothing_Waits;
      elsif E.Pressed = Escape then
         if In_Files and then Length (Path) > 0 then
            In_Files := False;
         else
            Quit (Leave);
         end if;
      elsif In_Files then
         case E.Pressed is
            when Up        => Lector.Tree.Move (Files, -1);
            when Down      => Lector.Tree.Move (Files, 1);
            when Page_Up   => Lector.Tree.Move (Files, -10);
            when Page_Down => Lector.Tree.Move (Files, 10);
            when Home      => Lector.Tree.Move (Files, Integer'First / 2);
            when End_Key   => Lector.Tree.Move (Files, Integer'Last / 2);
            when Enter | Right =>
               if Files.Cursor > 0
                 and then (E.Pressed = Enter
                           or else Files.Rows (Files.Cursor).Kind /= Lector.Tree.Folder_Row
                           or else not Files.Rows (Files.Cursor).Open)
               then
                  Choose (Files.Cursor);
               end if;
            when Left | Backspace => Lector.Tree.Left (Files);
            when Tab => In_Files := Length (Path) = 0;
            when others => null;
         end case;
      elsif Editing then
         if E.Ctrl then
            case E.Letter is
               when 'a' => Select_All (B);
               when 'c' =>
                  if Has_Selection (B) then
                     Set_Clipboard (Selected (B));
                  end if;
               when 'x' =>
                  if Has_Selection (B) then
                     Set_Clipboard (Selected (B));
                     Cut (B);
                  end if;
               when 'v' => Insert (B, Clipboard);
               when 'z' =>
                  if E.Shift then
                     Redo (B);
                  else
                     Undo (B);
                  end if;
               when 'y' => Redo (B);
               when 'b' => Toggle_Inline (B, Strong);
               when 'i' => Toggle_Inline (B, Emphasis);
               when 'e' => Toggle_Inline (B, Code);
               when 'k' => Act (Link_Button);
               when 'f' => Ask_Find (Replace => False);
               when 'h' => Ask_Find (Replace => True);
               when 'u' => Toggle_Tag (B, Underline);
               when others =>
                  case E.Pressed is
                     when Home => Text_Start (B, E.Shift);
                     when End_Key => Text_End (B, E.Shift);
                     when Left => Line_Start (B, E.Shift);
                     when Right => Line_End (B, E.Shift);
                     when others => null;
                  end case;
            end case;
         elsif On_Page then
            if E.Pressed not in Up | Down | Page_Up | Page_Down then
               Goal_X := -1;
            end if;
            declare
               X, Y : Integer;
               H    : Natural;
            begin
               case E.Pressed is
                  when Left      => Page_Step (Forward => False, Extend => E.Shift);
                  when Right     => Page_Step (Forward => True, Extend => E.Shift);
                  when Up        => Page_Vertical (-1, E.Shift);
                  when Down      => Page_Vertical (1, E.Shift);
                  when Page_Up   => Page_Vertical (-Natural'Max (1, Page_Shown * 9 / 10), E.Shift);
                  when Page_Down => Page_Vertical (Natural'Max (1, Page_Shown * 9 / 10), E.Shift);
                  when Home | End_Key =>
                     Page_Caret (X, Y, H);
                     Page_Go ((if E.Pressed = Home then 0 else 100_000), Y + H / 2, E.Shift);
                  when Backspace => Page_Backspace;
                  when Delete    => Page_Delete;
                  when Enter     => Page_Enter (B);
                  --  On an item, Tab nests it and Shift+Tab takes it up a level.
                  when Tab       =>
                     if E.Shift then
                        Outdent_Item (B);
                     elsif Can_Indent (B) then
                        Indent_Item (B);
                     elsif not (In_List (B, Bullets) or else In_List (B, Numbers)) then
                        Insert (B, [1 => ASCII.HT]);
                     end if;
                  when others    => null;
               end case;
            end;
         else
            case E.Pressed is
               when Left      => Left (B, E.Shift);
               when Right     => Right (B, E.Shift);
               when Up        => Up (B, 1, E.Shift);
               when Down      => Down (B, 1, E.Shift);
               when Page_Up   => Up (B, Positive'Max (1, Rows_Shown - 1), E.Shift);
               when Page_Down => Down (B, Positive'Max (1, Rows_Shown - 1), E.Shift);
               when Home      => Line_Start (B, E.Shift);
               when End_Key   => Line_End (B, E.Shift);
               when Backspace => Backspace (B);
               when Delete    => Delete (B);
               when Enter     => Insert (B, [1 => ASCII.LF]);
               when Tab       => Insert (B, [1 => ASCII.HT]);
               when others    => null;
            end case;
         end if;
         Edited;
      end if;
   end Key_Event;

   --  One event, through the layers that may take it first: the web
   --  question, the address line, an open menu; then the document.
   procedure Handle (E : Event; Leave : in out Boolean) is
      Editing : constant Boolean := not In_Files and then Length (Path) > 0;
   begin
      if E.Kind = Pointer_Moved then
         Pointer_X := E.X;   --  also while a menu is open: for the pointer's look
         Pointer_Y := E.Y;
      end if;
      if Recover_Box.Open then
         declare
            Said : Lector.Asking.Answer;
         begin
            Lector.Asking.Handle (Recover_Box, E, Said);
            case Said is
               when Lector.Asking.Yes =>
                  Select_All (B);
                  Insert (B, To_String (Recovered));
                  Text_Start (B);
                  Copy_Kept := True;   --  the copy is this text now
                  Note_Is := To_Unbounded_String ("The unsaved changes are back: Ctrl+S saves them, Undo leaves them");
                  Edited;
               when Lector.Asking.No =>
                  Note_Is := To_Unbounded_String ("The unsaved changes are kept until this document is changed");
               when Lector.Asking.None =>
                  if E.Kind = Close then
                     Leave := True;
                  end if;
            end case;
         end;
         return;
      end if;
      if Web_Box.Open then
         Web_Box_Event (E, Leave);
         return;
      end if;
      Forget_Question (E);
      if Address_For = Find_Text and then E.Kind in Key_Press | Typed then
         Find_Event (E);
         return;
      elsif Address_For /= No_Address and then E.Kind in Key_Press | Typed then
         Address_Event (E);
         return;
      end if;
      if Menu_Open then
         declare
            Done : Boolean;
         begin
            Menu_Event (E, Leave, Done);
            if Done then
               return;
            end if;
         end;
      end if;
      case E.Kind is
         when Close =>
            Keep_Place;
            Leave := True;   --  the window manager's close: the user chose it
         when Pointer_Moved =>
            Pointer_Event (E);
         when Button_Down =>
            Button_Down_Event (E);
         when Button_Up =>
            Dragging := False;
            Page_Drag := False;
            if Holding then
               Holding := False;
               if Contains (Buttons (Held), E.X, E.Y) then
                  Act (Held);
               end if;
            end if;
         when Wheel =>
            if Files_Area.Width > 0 and then Contains (Files_Area, Pointer_X, Pointer_Y)
              and then Show_Contents and then Scriptor.Books.Is_Open (Bk)
            then
               Bk.Top := Natural'Max (1, Bk.Top - Integer (E.Up_By * 3.0));
            elsif Reading and then Desk_Area.Width > 0 and then Contains (Desk_Area, Pointer_X, Pointer_Y) then
               if E.Up_By /= 0.0 then
                  Turn (Forward => E.Up_By < 0.0);
               end if;
            elsif Files_Area.Width > 0 and then Contains (Files_Area, Pointer_X, Pointer_Y) then
               Files.Top := Natural'Max (1, Files.Top - Integer (E.Up_By * 3.0));
               Files.Cursor := Natural'Min (Natural'Max (Files.Cursor, Files.Top), Files.Rows.Last_Index);
            elsif Desk_Area.Width > 0 and then Contains (Desk_Area, Pointer_X, Pointer_Y) then
               Follow := False;
               Scroll := Natural'Max (0, Scroll - Integer (E.Up_By * 3.0 * Float (Mono.Line_Height)));
            else
               Top_Line := Positive'Max
                 (1, Positive'Min (Line_Count (B), Top_Line - Integer (E.Up_By * 3.0)));
            end if;
         when Typed =>
            if Reading then
               if To_String (E.Text) = " " and then not In_Files then
                  Turn (Forward => True);
               end if;
            elsif Editing then
               Insert (B, To_String (E.Text));
               Edited;
            end if;
         when Key_Press =>
            Key_Event (E, Editing, Leave);
         when others => null;
      end case;
   end Handle;

   --  "--keys" for a test, done before a --shot: words for what the user
   --  does. Keys: enter tab esc left right up down home end pgup pgdn bksp
   --  del, each also as shift+KEY and ctrl+KEY; ctrl+LETTER, ctrl+shift+LETTER; "type:TEXT"
   --  types TEXT with _ for a space; "click:X,Y" and "drag:X,Y" (to there,
   --  the button held, then let go); "item:LABEL" an item of the open
   --  menu, "alt+LETTER".
   procedure Play (Script : String) is
      Leave : Boolean := False;
      I     : Positive := Script'First;

      function Key (K : Tabula.Windows.Key; Letter : Character := ' ';
                    Ctrl, Shift : Boolean := False) return Event
      is ((Kind => Key_Press, Pressed => K, Letter => Letter, Ctrl => Ctrl, Shift => Shift, Alt => False));

      function Named_Key (W : String) return Tabula.Windows.Key
      is (if W = "enter" then Enter elsif W = "tab" then Tab elsif W = "esc" then Escape
          elsif W = "left" then Left elsif W = "right" then Right elsif W = "up" then Up
          elsif W = "down" then Down elsif W = "home" then Home elsif W = "end" then End_Key
          elsif W = "pgup" then Page_Up elsif W = "pgdn" then Page_Down
          elsif W = "bksp" then Backspace elsif W = "del" then Delete else Other);

      procedure At_XY (W : String; X, Y : out Integer) is
         Comma : Natural := 0;
         Colon : Natural := 0;
      begin
         for K in W'Range loop
            if W (K) = ',' then
               Comma := K;
            elsif W (K) = ':' and then Colon = 0 then
               Colon := K;
            end if;
         end loop;
         X := Integer'Value (W (Colon + 1 .. Comma - 1));
         Y := Integer'Value (W (Comma + 1 .. W'Last));
      end At_XY;
   begin
      while I <= Script'Last loop
         declare
            J : Natural := I;
         begin
            while J <= Script'Last and then Script (J) /= ' ' loop
               J := J + 1;
            end loop;
            declare
               W : constant String := Script (I .. J - 1);
               X, Y : Integer;
            begin
               if W = "" then
                  null;
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "type:" then
                  declare
                     T : String := W (W'First + 5 .. W'Last);
                  begin
                     for Ch of T loop
                        if Ch = '_' then
                           Ch := ' ';
                        end if;
                     end loop;
                     for K in T'Range loop
                        Handle ((Kind => Typed, Text => To_Unbounded_String (T (K .. K))), Leave);
                     end loop;
                  end;
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "item:" then
                  --  An item of the open menu by its label, _ for a space.
                  declare
                     Name  : String := W (W'First + 5 .. W'Last);
                     Found : Boolean := False;
                  begin
                     for Ch of Name loop
                        if Ch = '_' then
                           Ch := ' ';
                        end if;
                     end loop;
                     Screen;   --  lays the menu out
                     for I in Item loop
                        if Menu_Open and then Item_Label (I) = Name and then In_Menu (I, Menu) then
                           Handle ((Kind => Pointer_Moved, X => Items (I).X + 2, Y => Items (I).Y + 2), Leave);
                           Handle ((Kind => Button_Down, X => Items (I).X + 2, Y => Items (I).Y + 2), Leave);
                           Handle ((Kind => Button_Up, X => Items (I).X + 2, Y => Items (I).Y + 2), Leave);
                           Found := True;
                           exit;
                        end if;
                     end loop;
                     if not Found then
                        raise Constraint_Error with "--keys: no item " & Name & " in an open menu";
                     end if;
                  end;
               elsif W'Length = 5 and then W (W'First .. W'First + 3) = "alt+" then
                  Handle ((Kind => Key_Press, Pressed => Other, Letter => W (W'Last), Ctrl => False, Shift => False,
                           Alt => True), Leave);
               elsif W'Length > 7 and then W (W'First .. W'First + 6) = "button:" then
                  --  A toolbar button by its label, _ for a space.
                  declare
                     Name : String := W (W'First + 7 .. W'Last);
                     Found : Boolean := False;
                  begin
                     for Ch of Name loop
                        if Ch = '_' then
                           Ch := ' ';
                        end if;
                     end loop;
                     for A in Action loop
                        if Label (A) = Name then
                           Handle ((Kind => Pointer_Moved, X => Buttons (A).X + 2, Y => Buttons (A).Y + 2), Leave);
                           Handle ((Kind => Button_Down, X => Buttons (A).X + 2, Y => Buttons (A).Y + 2), Leave);
                           Handle ((Kind => Button_Up, X => Buttons (A).X + 2, Y => Buttons (A).Y + 2), Leave);
                           Found := True;
                        end if;
                     end loop;
                     if not Found then
                        raise Constraint_Error with "--keys: no button " & Name;
                     end if;
                  end;
               elsif W'Length > 6 and then W (W'First .. W'First + 5) = "click:" then
                  At_XY (W, X, Y);
                  Handle ((Kind => Pointer_Moved, X => X, Y => Y), Leave);
                  Handle ((Kind => Button_Down, X => X, Y => Y), Leave);
                  Handle ((Kind => Button_Up, X => X, Y => Y), Leave);
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "drag:" then
                  At_XY (W, X, Y);
                  Handle ((Kind => Button_Down, X => Pointer_X, Y => Pointer_Y), Leave);
                  Handle ((Kind => Pointer_Moved, X => X, Y => Y), Leave);
                  Handle ((Kind => Button_Up, X => X, Y => Y), Leave);
               elsif W'Length = 12 and then W (W'First .. W'First + 10) = "ctrl+shift+" then
                  Handle (Key (Other, W (W'Last), Ctrl => True, Shift => True), Leave);
               elsif W'Length = 6 and then W (W'First .. W'First + 4) = "ctrl+" then
                  Handle (Key (Other, W (W'Last), Ctrl => True), Leave);
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "ctrl+"
                 and then Named_Key (W (W'First + 5 .. W'Last)) /= Other
               then
                  Handle (Key (Named_Key (W (W'First + 5 .. W'Last)), Ctrl => True), Leave);
               elsif W'Length > 6 and then W (W'First .. W'First + 5) = "shift+"
                 and then Named_Key (W (W'First + 6 .. W'Last)) /= Other
               then
                  Handle (Key (Named_Key (W (W'First + 6 .. W'Last)), Shift => True), Leave);
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "move:" then
                  At_XY (W, X, Y);
                  Handle ((Kind => Pointer_Moved, X => X, Y => Y), Leave);
               elsif Named_Key (W) /= Other then
                  Handle (Key (Named_Key (W)), Leave);
               else
                  raise Constraint_Error with "--keys: " & W & " is not known";
               end if;
               Screen;   --  where things are now, for the next click
            end;
            I := J + 1;
         end;
      end loop;
   end Play;

   procedure Prepare_Fonts (Pixels : Positive) is
   begin
      Prepare (P, Pixels);
      Set_Theme (P, Tabula.Paper);
      Font_Pixels := Pixels;
      Mono.Load (Code_Family, Pixels * 15 / 16);
   end Prepare_Fonts;

   Shot   : constant Natural := Option ("--shot");
   Frames : Natural := (if Option ("--frames") in 1 .. Argument_Count - 1
                        then Natural'Value (Argument (Option ("--frames") + 1)) else Natural'Last);
   --  A test's run of so many frames: Frames counts down, so it cannot say.
   Counted : constant Boolean := Option ("--frames") in 1 .. Argument_Count - 1;
begin
   if Option ("--help") > 0 then
      Usage;
      return;
   end if;

   if Ada.Directories.Exists (Named)
     and then Ada.Directories."=" (Ada.Directories.Kind (Named), Ada.Directories.Directory)
     and then Scriptor.Books.Root_Of (Named) = Ada.Directories.Full_Name (Named)
   then
      --  A book: read from where the reader left it, else its first chapter.
      declare
         Root  : constant String := Ada.Directories.Full_Name (Named);
         Where : Unbounded_String;
         Sheet : Natural;
      begin
         Scriptor.Books.Open (Bk, Root);
         Show_Contents := True;
         Show_Files := True;
         Lector.Tree.Load (Files, Root);
         Scriptor.Books.Recall (Bk, Where, Sheet);
         if Length (Where) > 0 then
            Open_Document (To_String (Where));
            Want_Sheet := Sheet;
            Reading_Sheet := Sheet;
         elsif Scriptor.Books.Opening_Chapter (Bk) > 0 then
            Open_Document (To_String (Bk.Entries (Scriptor.Books.Opening_Chapter (Bk)).Path));
         end if;
         Reading := Length (Path) > 0;
         Follow := False;
      end;
   elsif Ada.Directories.Exists (Named)
     and then Ada.Directories."=" (Ada.Directories.Kind (Named), Ada.Directories.Directory)
   then
      Lector.Tree.Load (Files, Named);
      In_Files := True;
      Show_Files := True;
   else
      declare
         Full   : constant String := Ada.Directories.Full_Name (Named);
         Folder : constant String := Ada.Directories.Containing_Directory (Full);
      begin
         if not Ada.Directories.Exists (Folder) then
            Ada.Text_IO.Put_Line ("scriptor: there is no folder " & Folder);
            Set_Exit_Status (Failure);
            return;
         end if;
         Open_Document (Full);
         Lector.Tree.Load (Files, Folder);
         Lector.Tree.Reveal (Files, Full);
      end;
   end if;

   if Shot > 0 then
      if Shot = Argument_Count then
         Usage;
         return;
      end if;
      declare
         Sized : constant Boolean :=
           Shot + 3 <= Argument_Count and then Argument (Shot + 2) (1) in '0' .. '9';
         W     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 2)) else 1400);
         H     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 3)) else 900);
      begin
         Prepare_Fonts (16);
         C.Resize (W, H);
         Screen;
         if Option ("--keys") in 1 .. Argument_Count - 1 then
            Play (Argument (Option ("--keys") + 1));
         end if;
         --  A test of keeping the work: the keys' changes seen, then a minute later.
         if Option ("--then-wait") > 0 then
            declare
               use type Ada.Calendar.Time;
            begin
               Keep_Work;
               Keep_Work (Ada.Calendar.Clock + 60.0);
            end;
         end if;
         Screen;
         C.Save (Argument (Shot + 1));
      end;
      return;
   end if;

   declare
      Win   : Window;
      Size  : Natural := 0;
      Leave : Boolean := False;
   begin
      Open (Win, "Scriptor", 1400, 900);
      while not Leave and then Frames > 0 loop
         declare
            Wanted : constant Positive := Positive (16.0 * Scale (Win));
         begin
            if Wanted /= Size then
               Size := Wanted;
               Prepare_Fonts (Size);
            end if;
         end;
         declare
            Busy : Boolean;
         begin
            Lector.Pictures.Keep_Fetching (Busy);
            if Lector.Pictures.Arrived /= Seen_Arrived then
               Seen_Arrived := Lector.Pictures.Arrived;
               Forget_Layout (P);   --  a picture came: lay the page out with it
            end if;
         end;
         Keep_Work;
         Fit (Win, C);
         Screen;
         Show (Win, C);
         Frames := Frames - 1;
         declare
            --  By the clock, not by events: a window is sent events of its
            --  own (shown again after each frame) that are not the user's.
            Half  : constant Long_Long_Integer := Long_Long_Integer (Blink_Time * 1000);   --  in ms
            function Since return Long_Long_Integer
            is (Long_Long_Integer (Ada.Calendar."-" (Ada.Calendar.Clock, Blink_Since) * 1000));
            Left  : constant Duration := Duration (Half - Since mod Half) / 1000;
            E     : Event := Next (Win, (if Counted then 0.05 else Left + 0.005));
         begin
            while E.Kind /= Nothing and then not Leave loop
               if E.Kind in Key_Press | Typed | Button_Down then
                  Blink_Since := Ada.Calendar.Clock;
               end if;
               Handle (E, Leave);
               E := Next (Win, 0.0);
            end loop;
            --  Shown in the even half-seconds since the last key; a test's shots keep it shown.
            Blink_On := Counted or else (Since / Half) mod 2 = 0;
            Set_Pointer (Win, Pointer_Look);
         end;
      end loop;
   end;
exception
   when others =>
      --  Whatever went wrong, the work is kept before Scriptor stops.
      if Length (Path) > 0 and then Modified (B) then
         declare
            Ok : Boolean;
         begin
            Scriptor.Recovery.Keep (To_String (Path), Scriptor.Buffers.Text (B), Ok);
         end;
      end if;
      raise;
end Scriptor.Main;
