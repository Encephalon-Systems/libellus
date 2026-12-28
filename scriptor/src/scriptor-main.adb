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
--  typed in too). Everything that changes the text has a button
--  on the toolbar (headings, bold, italic, code, lists, quotes, code
--  blocks, links, pictures, a line across), as well as Save, Undo, Redo,
--  Cut, Copy and Paste, so no Markdown need be known.
--
--  Keys: typing, Backspace, Delete, the arrows, Home, End, Page Up/Down;
--  with Shift they select; Ctrl+Home, Ctrl+End go to either end. Ctrl+A
--  selects all; Ctrl+X, Ctrl+C, Ctrl+V; Ctrl+Z undoes and Ctrl+Y (or
--  Ctrl+Shift+Z) redoes; Ctrl+S saves; Ctrl+B bold, Ctrl+I italic, Ctrl+E
--  code, Ctrl+K a link. Ctrl+O goes to the files and Esc comes back. Esc
--  leaves.
--  Nothing is lost unasked: leaving, or opening another document, with
--  unsaved changes asks for the same key again first.
with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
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
with Lector.Tree;
use type Lector.Tree.Row_Kind;
with Scriptor.Buffers;      use Scriptor.Buffers;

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
                            & "[--frames N] [--no-files] [--keys KEYS]");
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

   Show_Files : Boolean := Option ("--no-files") = 0;
   In_Files   : Boolean := False;
   Files_Area : Rect := (0, 0, 0, 0);
   Edit_Area  : Rect := (0, 0, 0, 0);   --  the text, inside its panel
   Page_Area  : Rect := (0, 0, 0, 0);
   Pointer_X, Pointer_Y : Integer := -1;
   Dragging   : Boolean := False;
   Show_Markdown : Boolean := False;   --  the Markdown beside the page
   On_Page    : Boolean := True;       --  the keys go to the page, not the Markdown
   Page_Drag  : Boolean := False;
   Goal_X     : Integer := -1;         --  where Up and Down keep to on the page, -1 for none
   To_Caret   : Boolean := False;      --  scroll the page to the cursor when it is next drawn

   --  Link and Picture ask where to, on the status bar.
   type Asking_For is (No_Address, Link_Address, Picture_Address);
   Address_For : Asking_For := No_Address;
   Address     : Fenestra.Widgets.Text_Input;

   Top_Line   : Positive := 1;     --  the first line shown
   Left_Px    : Natural := 0;      --  the text scrolled to the left, in pixels
   Rows_Shown : Positive := 1;
   Scroll     : Natural := 0;      --  the page's
   Page_Shown : Natural := 0;
   Follow     : Boolean := True;   --  the page keeps up with the cursor
   Gutter     : Natural := 0;

   --  The toolbar: a button for everything that changes the text.
   type Action is
     (Files_Button, Markdown_Button, Save_Button, Undo_Button, Redo_Button, Cut_Button, Copy_Button, Paste_Button,
      Paragraph_Button, H1_Button, H2_Button, H3_Button, Bold_Button, Italic_Button, Code_Button,
      Bullets_Button, Numbers_Button, Quote_Button, Code_Block_Button, Link_Button, Picture_Button,
      Rule_Button);

   function Label (A : Action) return String
   is (case A is
          when Files_Button => "Files", when Markdown_Button => "Markdown",
          when Save_Button => "Save", when Undo_Button => "Undo",
          when Redo_Button => "Redo", when Cut_Button => "Cut", when Copy_Button => "Copy",
          when Paste_Button => "Paste", when Paragraph_Button => "Paragraph",
          when H1_Button => "Heading 1", when H2_Button => "Heading 2", when H3_Button => "Heading 3",
          when Bold_Button => "Bold", when Italic_Button => "Italic", when Code_Button => "Code",
          when Bullets_Button => "Bullets", when Numbers_Button => "Numbers", when Quote_Button => "Quote",
          when Code_Block_Button => "Code block", when Link_Button => "Link",
          when Picture_Button => "Picture", when Rule_Button => "Line");

   --  A wider gap after these: the toolbar's groups.
   Ends_Group : constant array (Action) of Boolean :=
     [Save_Button | Redo_Button | Paste_Button | H3_Button | Code_Button | Code_Block_Button => True,
      others => False];

   Buttons    : array (Action) of Rect := [others => (0, 0, 0, 0)];
   Held       : Action := Files_Button;   --  the button pressed, while it is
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

   procedure Open_Document (Name : String) is
      Full : constant String := Ada.Directories.Full_Name (Name);
   begin
      if Ada.Directories.Exists (Full) then
         Load (B, Read_File (Full));
         Note_Is := Null_Unbounded_String;
      else
         Load (B, "");
         Note_Is := To_Unbounded_String ("A new document: Ctrl+S makes it");
      end if;
      Path := To_Unbounded_String (Full);
      Top_Line := 1;
      Left_Px := 0;
      Scroll := 0;
      Follow := True;
      In_Files := False;
   exception
      when E : others =>
         Note_Is := To_Unbounded_String (Ada.Directories.Simple_Name (Name) & " cannot be opened" & Reason (E));
   end Open_Document;

   --  Written beside the document and then put in its place, so a failed
   --  save leaves the last one whole.
   procedure Save is
      package SIO renames Ada.Streams.Stream_IO;
      Name : constant String := To_String (Path);
      Temp : constant String := Name & ".scriptor-saving";
      F    : SIO.File_Type;
      Done : Boolean;
   begin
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
      Note_Is := To_Unbounded_String ("Saved " & Ada.Directories.Simple_Name (Name));
      Lector.Tree.Load (Files, Lector.Tree.Folder_Of (Files));
      Lector.Tree.Reveal (Files, Name);
   exception
      when E : others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         if Ada.Directories.Exists (Temp) then
            Ada.Directories.Delete_File (Temp);
         end if;
         Note_Is := To_Unbounded_String ("Not saved" & Reason (E));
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
               if not In_Files and then not On_Page and then N = Line_Of (B, Cursor (B)) then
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

   function State (A : Action) return Button_State is
      Here : constant Boolean :=
        Pointer_X >= 0 and then Pointer_Y >= 0 and then Contains (Buttons (A), Pointer_X, Pointer_Y);
      On   : Boolean := False;   --  what the cursor's text already is
   begin
      if A not in Files_Button | Markdown_Button and then not Has_Document then
         return Disabled;
      end if;
      case A is
         when Save_Button => if not Modified (B) then return Disabled; end if;
         when Undo_Button => if not Can_Undo (B) then return Disabled; end if;
         when Redo_Button => if not Can_Redo (B) then return Disabled; end if;
         when Cut_Button | Copy_Button => if not Has_Selection (B) then return Disabled; end if;
         when Files_Button => On := Show_Files;
         when Markdown_Button => On := Show_Markdown;
         when H1_Button => On := Heading_Of (B) = 1;
         when H2_Button => On := Heading_Of (B) = 2;
         when H3_Button => On := Heading_Of (B) = 3;
         when Bold_Button => On := Inline_Mark (B, Strong);
         when Italic_Button => On := Inline_Mark (B, Emphasis);
         when Code_Button => On := Inline_Mark (B, Code);
         when others => null;
      end case;
      return (if (Holding and then Held = A and then Here) or else On then Pressed
              elsif Here then Hovered else Idle);
   end State;

   procedure Act (A : Action) is
   begin
      if State (A) = Disabled then
         return;
      end if;
      case A is
         when Files_Button =>
            Show_Files := not Show_Files;
            In_Files := Show_Files and then not Has_Document;
            return;
         when Markdown_Button =>
            Show_Markdown := not Show_Markdown;
            On_Page := On_Page or else not Show_Markdown;
            Forget_Layout (P);   --  the page's width changes
            return;
         when Save_Button => Save; return;
         when Undo_Button => Undo (B);
         when Redo_Button => Redo (B);
         when Cut_Button =>
            Set_Clipboard (Selected (B));
            Cut (B);
         when Copy_Button => Set_Clipboard (Selected (B));
         when Paste_Button => Insert (B, Clipboard);
         when Paragraph_Button => Set_Heading (B, 0);
         when H1_Button => Set_Heading (B, (if Heading_Of (B) = 1 then 0 else 1));
         when H2_Button => Set_Heading (B, (if Heading_Of (B) = 2 then 0 else 2));
         when H3_Button => Set_Heading (B, (if Heading_Of (B) = 3 then 0 else 3));
         when Bold_Button => Toggle_Inline (B, Strong);
         when Italic_Button => Toggle_Inline (B, Emphasis);
         when Code_Button => Toggle_Inline (B, Code);
         when Bullets_Button => Toggle_List (B, Bullets);
         when Numbers_Button => Toggle_List (B, Numbers);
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
            W : constant Positive := Button_Width (Look, Label (A));
         begin
            if X + W > Area.X + Area.Width and then X > Area.X then
               X := Area.X;
               Y := Y + H + G / 2;
            end if;
            Buttons (A) := (X, Y, W, H);
            X := X + W + (if Ends_Group (A) then 2 * G else G / 2);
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
         return (if Files.Rows.Is_Empty then "No Markdown files here: start Scriptor with a new file's name"
                 else "Choose a document on the left");
      elsif In_Files then
         return "Up, Down: choose   Enter: open   Esc: back to the text";
      elsif D /= null and then D.Result /= Parsed then
         return "Only the start of the document is shown";
      end if;
      return "Select text, then a button above, to format it   Ctrl+O: the files   Esc: leave";
   end Note;

   --  Words as a reader counts them: runs of letters and digits, the
   --  Markdown's marks not among them.
   function Words_In (S : String) return String is
      Count   : Natural := 0;
      In_Word : Boolean := False;
   begin
      for Ch of S loop
         if Ch in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' or else Character'Pos (Ch) >= 16#80# then
            if not In_Word then
               Count := Count + 1;
            end if;
            In_Word := True;
         elsif Ch /= ''' then
            In_Word := False;
         end if;
      end loop;
      declare
         Image : constant String := Natural'Image (Count);
      begin
         return (if Count = 1 then "1 word" else Image (2 .. Image'Last) & " words");
      end;
   end Words_In;

   procedure Screen is
      Look   : constant access Style := Lector.Pages.Look (P);
      Bars   : constant Positive := Bar_Height (Look.all);
      All_Of : constant Rect := C.Bounds;
      G      : constant Positive := Gap (Look.all);
      Side   : constant Natural :=
        (if Show_Files and then All_Of.Width >= 60 * G
         then Natural'Max (14 * G, Natural'Min (All_Of.Width / 5, 22 * G)) else 0);
      Name   : constant String :=
        (if Length (Path) = 0 then "" else Ada.Directories.Simple_Name (To_String (Path)));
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
         Button (Look.all, C, Buttons (A), Label (A), State (A));
      end loop;
      declare
         Body_Area : constant Rect := (G, Top, All_Of.Width - 2 * G, All_Of.Height - Bars - G - Top);
         Rest_X    : constant Natural := Body_Area.X + (if Side > 0 then Side + G else 0);
         Rest_W    : constant Natural := Body_Area.X + Body_Area.Width - Rest_X;
         Half      : constant Natural := (Rest_W - 2 * G) / 2;
         Inside    : Rect;
      begin
         Files_Area := (0, 0, 0, 0);
         if Side > 0 then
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
         if Show_Markdown then
            Panel (Look.all, C, (Rest_X, Body_Area.Y, Half, Body_Area.Height), "MARKDOWN", Inside,
                   Focused => not In_Files and then not On_Page and then Length (Path) > 0);
            if Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 and then Length (Path) > 0 then
               Edit_Area := Inside;
               Draw_Text (Look.all, Inside);
            end if;
         end if;

         --  The page.
         declare
            Page_X : constant Natural := (if Show_Markdown then Rest_X + Half + G else Rest_X);
            Bar_W  : constant Positive := G;
            Area   : constant Rect :=
              (Page_X, Body_Area.Y, Body_Area.X + Body_Area.Width - Page_X - Bar_W - G / 2, Body_Area.Height);
         begin
            Panel (Look.all, C, Area, "PAGE", Inside,
                   Focused => On_Page and then not In_Files and then Length (Path) > 0);
            Page_Area := (0, 0, 0, 0);
            if Length (Path) > 0 and then Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 then
               Read_Again;
               Page_Area := Inside;
               if Laid_Width (P) /= Inside.Width then
                  Lay_Out (P, To_String (Source), D.all, Text.all, Inside.Width);
               end if;
               Page_Shown := Inside.Height;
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
               Scroll := Natural'Min (Scroll, Natural'Max (0, Height (P) - Page_Shown));
               Draw_Editing (P, C, Inside, Scroll, Selection_First (B), Selection_Last (B), Cursor (B),
                             Cursor_Shown => On_Page and then not In_Files);
               Scrollbar (Look.all, C, (Area.X + Area.Width + G / 2, Body_Area.Y, Bar_W, Body_Area.Height),
                          Height (P), Page_Shown, Scroll);
            end if;
         end;
      end;
      if Address_For /= No_Address then
         declare
            Ask   : constant String :=
              (if Address_For = Link_Address then "LINK TO" else "PICTURE FROM");
            Row   : constant Rect := (0, All_Of.Height - Bars, All_Of.Width, Bars);
            Lead  : constant Natural := Look.Bold.Width (Ask) + 3 * G;
         begin
            Bar (Look.all, C, Row, Ask, "Enter: put it in   Esc: no");
            Field (Look.all, C, (Lead, Row.Y + 2, Natural'Max (1, All_Of.Width * 2 / 3 - Lead), Bars - 4),
                   Address, Focused => True,
                   Hint => (if Address_For = Link_Address then "an address: https://... or another document"
                            else "where the picture is: a file or an address"));
         end;
         return;
      end if;
      Bar (Look.all, C, (0, All_Of.Height - Bars, All_Of.Width, Bars), Note,
           (if Length (Path) = 0 then ""
            elsif Show_Markdown and then not On_Page
            then "Line" & Positive'Image (Line_Of (B, Cursor (B)))
                 & ", column" & Natural'Image (Column_Of (B, Cursor (B)) + 1)
            else Words_In (Scriptor.Buffers.Text (B))));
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

   procedure Handle (E : Event; Leave : in out Boolean) is
      Editing : constant Boolean := not In_Files and then Length (Path) > 0;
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
      if Address_For /= No_Address and then E.Kind in Key_Press | Typed then
         if E.Kind = Typed then
            Fenestra.Widgets.Insert (Address, To_String (E.Text));
         elsif E.Ctrl and then E.Letter = 'v' then
            Fenestra.Widgets.Insert (Address, Clipboard);
         else
            case E.Pressed is
               when Escape => Address_For := No_Address;
               when Enter =>
                  declare
                     Where : constant String := Fenestra.Widgets.Take (Address);
                  begin
                     if Where /= "" then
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
         return;
      end if;
      case E.Kind is
         when Close =>
            Leave := True;   --  the window manager's close: the user chose it
         when Pointer_Moved =>
            Pointer_X := E.X;
            Pointer_Y := E.Y;
            if Page_Drag and then Page_Area.Width > 0 then
               Page_Go (E.X - Page_Area.X, E.Y - Page_Area.Y + Scroll, Extend => True);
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
         when Button_Down =>
            for A in Action loop
               if Contains (Buttons (A), E.X, E.Y) then
                  Held := A;
                  Holding := True;
                  return;   --  done when the button is let go over it
               end if;
            end loop;
            if Files_Area.Width > 0 and then Contains (Files_Area, E.X, E.Y) then
               In_Files := True;
               declare
                  I : constant Natural := Lector.Tree.Row_At (Files, Look (P).all, Files_Area, E.X, E.Y);
               begin
                  if I > 0 then
                     Choose (I);
                  end if;
               end;
            elsif Page_Area.Width > 0 and then Contains (Page_Area, E.X, E.Y) then
               In_Files := False;
               On_Page := True;
               Goal_X := -1;
               Page_Go (E.X - Page_Area.X, E.Y - Page_Area.Y + Scroll, Extend => False);
               Page_Drag := True;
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
            if Files_Area.Width > 0 and then Contains (Files_Area, Pointer_X, Pointer_Y) then
               Files.Top := Natural'Max (1, Files.Top - Integer (E.Up_By * 3.0));
               Files.Cursor := Natural'Min (Natural'Max (Files.Cursor, Files.Top), Files.Rows.Last_Index);
            elsif Page_Area.Width > 0 and then Contains (Page_Area, Pointer_X, Pointer_Y) then
               Follow := False;
               Scroll := Natural'Max (0, Scroll - Integer (E.Up_By * 3.0 * Float (Mono.Line_Height)));
            else
               Top_Line := Positive'Max
                 (1, Positive'Min (Line_Count (B), Top_Line - Integer (E.Up_By * 3.0)));
            end if;
         when Typed =>
            if Editing then
               Insert (B, To_String (E.Text));
               Edited;
            end if;
         when Key_Press =>
            if E.Ctrl and then E.Letter = 'o' then
               Show_Files := True;
               In_Files := True;
               if Length (Path) > 0 then
                  Lector.Tree.Reveal (Files, To_String (Path));
               end if;
            elsif E.Ctrl and then E.Letter = 's' then
               Save;
               Asked := Nothing_Waits;
            elsif E.Pressed = Escape then
               if In_Files and then Length (Path) > 0 then
                  In_Files := False;
               elsif Modified (B) and then Asked /= Leave_Waits then
                  Asked := Leave_Waits;
               else
                  Leave := True;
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
                        when Tab       => Insert (B, [1 => ASCII.HT]);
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
         when others => null;
      end case;
   end Handle;

   --  "--keys" for a test, done before a --shot: words for what the user
   --  does. Keys: enter tab esc left right up down home end pgup pgdn bksp
   --  del, each also as shift+KEY and ctrl+KEY; ctrl+LETTER; "type:TEXT"
   --  types TEXT with _ for a space; "click:X,Y" and "drag:X,Y" (to there,
   --  the button held, then let go).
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
                  Handle ((Kind => Button_Down, X => X, Y => Y), Leave);
                  Handle ((Kind => Button_Up, X => X, Y => Y), Leave);
               elsif W'Length > 5 and then W (W'First .. W'First + 4) = "drag:" then
                  At_XY (W, X, Y);
                  Handle ((Kind => Button_Down, X => Pointer_X, Y => Pointer_Y), Leave);
                  Handle ((Kind => Pointer_Moved, X => X, Y => Y), Leave);
                  Handle ((Kind => Button_Up, X => X, Y => Y), Leave);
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
      Mono.Load ("Noto Sans Mono", Pixels * 15 / 16);
   end Prepare_Fonts;

   Shot   : constant Natural := Option ("--shot");
   Frames : Natural := (if Option ("--frames") in 1 .. Argument_Count - 1
                        then Natural'Value (Argument (Option ("--frames") + 1)) else Natural'Last);
begin
   if Option ("--help") > 0 then
      Usage;
      return;
   end if;

   if Ada.Directories.Exists (Named)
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
         Fit (Win, C);
         Screen;
         Show (Win, C);
         Frames := Frames - 1;
         declare
            E : Event := Next (Win, (if Frames < Natural'Last then 0.05 else 60.0));
         begin
            while E.Kind /= Nothing and then not Leave loop
               Handle (E, Leave);
               E := Next (Win, 0.0);
            end loop;
         end;
      end loop;
   end;
end Scriptor.Main;
