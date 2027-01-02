--  CommonMark documents in a window. On the left, the Markdown documents
--  under the document's folder, as a tree; on the right, the document.
--
--    lector [FILE | FOLDER]            in a window (the current folder by default)
--    lector FILE --shot OUT.ppm [W H]  drawn without a display, saved
--    lector FILE --frames N           leave after N frames (a test)
--    lector FILE --shot OUT.ppm W H --point X Y   with the pointer there
--    ... --no-files                    without the list of files
--    ... --keys "tab down enter"       what the user does, before the shot (a test)
--
--  The page: the wheel, the arrows, Page Up/Down, Home and End scroll.
--  The files: a click opens a document, or opens or closes a folder (its
--  button, ▸ or ▾); or Tab to them: Up and Down choose, Enter or Right
--  opens, Left closes a folder or goes to the one it is in.
--  Ctrl+B shows or hides it; Esc leaves. With the pointer on a link or a
--  picture, the status bar says where it leads. Lector never opens it.
with Ada.Characters.Handling; use Ada.Characters.Handling;
with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Fenestra.Geometry;     use Fenestra.Geometry;
with Libellus.Blocks;       use Libellus.Blocks;
with Libellus.Inlines;
with Tabula.Canvases;       use Tabula.Canvases;
with Tabula.Widgets;        use Tabula.Widgets;
with Tabula.Windows;        use Tabula.Windows;
with Lector.Tree;
use type Lector.Tree.Row_Kind;
with Lector.Pages;          use Lector.Pages;
with Lector.Asking;
with Lector.Pictures;

procedure Lector.Main is

   --  Larger documents are not read: Libellus would need several times
   --  this in memory.
   Largest : constant := 64 * 1024 * 1024;

   type Document_Access is access Libellus.Blocks.Document;
   type Content_Access is access Libellus.Inlines.Content;
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Blocks.Document, Document_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Inlines.Content, Content_Access);

   procedure Usage is
   begin
      Ada.Text_IO.Put_Line ("usage: lector [FILE | FOLDER] [--shot OUT.ppm [WIDTH HEIGHT]] [--point X Y] "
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

   --  What was named, or the current folder.
   Named : constant String :=
     (if Argument_Count >= 1 and then Argument (1) (Argument (1)'First) /= '-'
      then Argument (1) else Ada.Directories.Current_Directory);

   Source  : Unbounded_String;
   D       : Document_Access;
   Text    : Content_Access;
   Path    : Unbounded_String;    --  the document shown, "" for none
   Problem : Unbounded_String;    --  why the last one asked for is not shown

   Files  : Lector.Tree.Files;

   P      : Page;
   C      : Canvas;
   Scroll : Natural := 0;
   Shown  : Natural := 0;         --  the page's height on screen, for paging

   Show_Files : Boolean := Option ("--no-files") = 0;
   In_Files   : Boolean := False;  --  the keyboard moves in the list
   Files_Area : Rect := (0, 0, 0, 0);
   Pointer_X, Pointer_Y : Integer := -1;

   --  Pictures on the web: fetched only if the reader says so, for each document.
   Web_Box      : Lector.Asking.Box;
   Web_Answered : Boolean := False;
   Seen_Arrived : Natural := 0;
   Fetch_Wait   : Boolean := False;   --  a picture is coming: look again soon

   procedure Read_Into (Name : String) is
      package SIO renames Ada.Streams.Stream_IO;
      F    : SIO.File_Type;
      Size : constant Ada.Directories.File_Size := Ada.Directories.Size (Name);
   begin
      if Long_Long_Integer (Size) > Largest then
         raise Constraint_Error with "the file is larger than 64 MB";
      end if;
      declare
         S : String (1 .. Natural (Size));
      begin
         SIO.Open (F, SIO.In_File, Name);
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
         Source := To_Unbounded_String (S);
      end;
   exception
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         raise;
   end Read_Into;

   --  Read a document and show it from its top. When it cannot be read,
   --  the one shown stays, and the status bar says why.
   Title_Shown : Unbounded_String;   --  the document's title, for the title bar

   procedure Open_Document (Name : String) is
   begin
      Read_Into (Name);
      Free (D);
      Free (Text);
      declare
         S : constant String := To_String (Source);
      begin
         D := new Libellus.Blocks.Document
           (Max_Nodes => Node_Id (2 * S'Length + 2), Max_Lines => Line_Id (S'Length + 1));
         Text := new Libellus.Inlines.Content
           (Libellus.Inlines.Text_Room (S), Libellus.Inlines.Inline_Room (S), D.Max_Nodes,
            Libellus.Inlines.Reference_Room (S), Libellus.Inlines.Label_Room (S),
            Libellus.Inlines.Stack_Room (S));
         Parse (S, D.all);
         Libellus.Inlines.Read (S, D.all, Text.all);
      end;
      Path := To_Unbounded_String (Ada.Directories.Full_Name (Name));
      Title_Shown := To_Unbounded_String (Lector.Tree.Title_Of (To_String (Path)));
      Set_Folder (P, Ada.Directories.Containing_Directory (To_String (Path)) & "/");
      Lector.Pictures.Forget_Web;
      Web_Answered := False;
      Web_Box.Open := False;
      Problem := Null_Unbounded_String;
      Scroll := 0;
      Forget_Layout (P);
   exception
      when E : others =>
         declare
            --  The reason without the path, which the message often begins with.
            Why  : constant String := Ada.Exceptions.Exception_Message (E);
            From : Positive := Why'First;
         begin
            for K in Why'First .. Why'Last - 1 loop
               if Why (K .. K + 1) = ": " then
                  From := K + 2;
               end if;
            end loop;
            Problem := To_Unbounded_String
              (Ada.Directories.Simple_Name (Name) & " cannot be read"
               & (if From <= Why'Last then ": " & Why (From .. Why'Last) else ""));
         end;
   end Open_Document;

   --  Open the files' row I: a document is shown, a folder opened or
   --  closed, and the row to go up lists the folder above.
   function Is_Book (Folder : String) return Boolean is
     (Ada.Directories.Exists (Folder & "/metadata.md")
      and then Ada.Directories.Exists (Folder & "/book")
      and then Ada.Directories."=" (Ada.Directories.Kind (Folder & "/book"), Ada.Directories.Directory));

   procedure Choose (I : Positive) is
      R : constant Lector.Tree.Row := Files.Rows (I);
   begin
      case R.Kind is
         when Lector.Tree.Parent_Row =>
            Lector.Tree.Load (Files, Ada.Directories.Containing_Directory (R.Path), Open_Too => R.Path);
         when Lector.Tree.Folder_Row =>
            Lector.Tree.Toggle (Files, I);
            Files.Cursor := I;
            --  A .mdeb book (metadata.md and book/ in it): its contents
            --  (else its front matter) shown as it opens.
            if not R.Open and then Is_Book (R.Path) then
               Open_Document (R.Path & (if Ada.Directories.Exists (R.Path & "/contents.md")
                                        then "/contents.md" else "/metadata.md"));
            end if;
         when Lector.Tree.File_Row =>
            Open_Document (R.Path);
            Files.Cursor := I;
      end case;
   end Choose;

   function Shown_Name return String
   is (if Length (Path) = 0 then "" else To_String (Title_Shown));

   function Web_Question return String is
      N : constant Natural := Lector.Pictures.Web_Asked;
   begin
      return "This document shows" & (if N = 1 then " a picture" else Natural'Image (N) & " pictures")
        & " from the web. Fetching " & (if N = 1 then "it" else "them") & " lets the sites "
        & (if N = 1 then "it is" else "they are") & " on see your address and when you read this."
        & " Fetch " & (if N = 1 then "it" else "them") & " for this document?";
   end Web_Question;

   --  The note on the status bar.
   function Note return String is
   begin
      if Length (Problem) > 0 then
         return To_String (Problem);
      elsif D = null then
         return (if Files.Rows.Is_Empty then "No Markdown files here" else "Choose a document on the left");
      end if;
      case D.Result is
         when Parsed => null;
         when Out_Of_Nodes | Out_Of_Lines => return "Only the start of the document fitted";
         when Too_Long => return "The document is too long to read";
      end case;
      return (if In_Files
              then "Up, Down: choose   Enter: open   Left: close   Tab: the page   Ctrl+B: hide   Esc: leave"
              elsif Show_Files then "Arrows, Page Up/Down, Home, End: move   Tab: the files   Esc: leave"
              else "Arrows, Page Up/Down, Home, End: move   Ctrl+B: show files   Esc: leave");
   end Note;

   procedure Screen is
      Look   : constant access Style := Lector.Pages.Look (P);
      Bars   : constant Positive := Bar_Height (Look.all);
      All_Of : constant Rect := C.Bounds;
      Gap    : constant Positive := Tabula.Widgets.Gap (Look.all);
      Leads  : Unbounded_String;   --  where the link under the pointer does
      Side   : constant Natural :=
        (if Show_Files and then All_Of.Width >= 40 * Gap
         then Natural'Max (14 * Gap, Natural'Min (All_Of.Width / 4, 24 * Gap)) else 0);
   begin
      C.Clear (Look.Look.Ground);
      if All_Of.Height <= 2 * Bars + 4 * Gap or else All_Of.Width <= 8 * Gap then
         return;   --  too small to show anything
      end if;
      Bar (Look.all, C, Take_Top (All_Of, Bars), "LECTOR", Shown_Name, Strong => True);
      declare
         Body_Area : constant Rect := (Gap, Bars + Gap, All_Of.Width - 2 * Gap, All_Of.Height - 2 * Bars - 2 * Gap);
         Page_X    : constant Natural := Body_Area.X + (if Side > 0 then Side + Gap else 0);
         Bar_W     : constant Positive := Gap;
         Text_Area : constant Rect :=
           (Page_X, Body_Area.Y, Body_Area.X + Body_Area.Width - Page_X - Bar_W - Gap / 2, Body_Area.Height);
      begin
         Files_Area := (0, 0, 0, 0);
         if Side > 0 then
            declare
               Inside : Rect;
               Where  : constant String := Ada.Directories.Simple_Name (Lector.Tree.Folder_Of (Files));
            begin
               Panel (Look.all, C, (Body_Area.X, Body_Area.Y, Side, Body_Area.Height),
                      "FILES IN " & (if Where = "" then "/" else Where), Inside, Focused => In_Files);
               if Valid (Inside) and then Inside.Width > 0 and then Inside.Height > 0 then
                  Lector.Tree.Draw (Files, Look.all, C, Inside, To_String (Path), In_Files);
                  Files_Area := Inside;
               end if;
            end;
         end if;

         C.Fill (Text_Area, Look.Look.Surface);
         C.Frame (Text_Area, (if In_Files or else Side = 0 then Look.Look.Line else Look.Look.Accent), Look.Unit);
         if D /= null then
            if Laid_Width (P) /= Text_Area.Width then
               Lay_Out (P, To_String (Source), D.all, Text.all, Text_Area.Width);
            end if;
            Shown := Text_Area.Height;
            Scroll := Natural'Min (Scroll, Natural'Max (0, Height (P) - Shown));
            declare
               Seen : constant Rect := Inner (Text_Area, Look.Unit);
            begin
               Draw (P, C, Seen, Scroll);
               if Pointer_X in Seen.X .. Seen.X + Seen.Width - 1
                 and then Pointer_Y in Seen.Y .. Seen.Y + Seen.Height - 1
               then
                  Leads := To_Unbounded_String (Link_At (P, Pointer_X - Seen.X, Pointer_Y - Seen.Y + Scroll));
               end if;
            end;
            Scrollbar (Look.all, C, (Text_Area.X + Text_Area.Width + Gap / 2, Body_Area.Y, Bar_W, Body_Area.Height),
                       Height (P), Shown, Scroll);
         end if;
      end;
      --  Last, when the page's height is known.
      Bar (Look.all, C, (0, All_Of.Height - Bars, All_Of.Width, Bars),
           (if Length (Leads) > 0 then "Leads to " & To_String (Leads) else Note),
           (if D /= null and then Height (P) > Shown
            then Natural'Image (100 * Natural'Min (Height (P), Scroll + Shown) / Height (P)) & "%" else ""));
      if not Web_Answered and then Lector.Pictures.Web_Asked > 0 and then not Web_Box.Open then
         Lector.Asking.Ask (Web_Box);
      end if;
      Lector.Asking.Draw (Web_Box, Look.all, C, "PICTURES ON THE WEB", Web_Question, "Fetch pictures", "Not now");
   end Screen;

   procedure Move (By : Integer) is
   begin
      Scroll := Natural'Max (0, Scroll + By);   --  Screen keeps it within the page
   end Move;

   Step : Natural := 0;   --  one line of text, for the arrows and the wheel

   procedure Handle (E : Event; Leave : in out Boolean) is
   begin
      if Web_Box.Open then
         declare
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
                  Leave := E.Kind = Close;
            end case;
         end;
         return;
      end if;
      case E.Kind is
         when Close => Leave := True;
         when Pointer_Moved =>
            Pointer_X := E.X;
            Pointer_Y := E.Y;
         when Button_Down =>
            declare
               I : constant Natural :=
                 (if Files_Area.Width > 0
                  then Lector.Tree.Row_At (Files, Look (P).all, Files_Area, E.X, E.Y) else 0);
            begin
               if I > 0 then
                  In_Files := True;
                  Choose (I);
               elsif Files_Area.Width > 0 then
                  In_Files := Contains (Files_Area, E.X, E.Y);
               end if;
            end;
         when Wheel =>
            if Files_Area.Width > 0 and then Contains (Files_Area, Pointer_X, Pointer_Y) then
               Files.Top := Natural'Max (1, Files.Top - Integer (E.Up_By * 3.0));
               Files.Cursor := Natural'Min (Natural'Max (Files.Cursor, Files.Top), Files.Rows.Last_Index);
            else
               Move (-Integer (E.Up_By * 3.0 * Float (Step)));
            end if;
         when Key_Press =>
            if E.Ctrl and then E.Letter = 'b' then
               Show_Files := not Show_Files;
               In_Files := In_Files and then Show_Files;
            elsif E.Pressed = Escape then
               Leave := True;
            elsif E.Pressed = Tab then
               In_Files := Show_Files and then not In_Files;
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
                  when others => null;
               end case;
            else
               case E.Pressed is
                  when Up        => Move (-Step);
                  when Down      => Move (Step);
                  when Page_Up   => Move (-(Shown * 9 / 10));
                  when Page_Down => Move (Shown * 9 / 10);
                  when Home      => Scroll := 0;
                  when End_Key   => Scroll := Natural'Last / 2;
                  when others    => null;
               end case;
            end if;
         when others => null;
      end case;
   end Handle;

   --  "--keys" for a test: words standing for what the user does, done
   --  before a --shot. Keys: tab down up left right enter home end pgup
   --  pgdn ctrl+b; "click:X,Y" presses the button there.
   procedure Play (Script : String) is
      Leave : Boolean := False;
      I     : Positive := Script'First;
      function Key (K : Tabula.Windows.Key; Letter : Character := ' '; Ctrl : Boolean := False) return Event
      is ((Kind => Key_Press, Pressed => K, Letter => Letter, Ctrl => Ctrl, Shift => False, Alt => False));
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
            begin
               if W = "tab" then Handle (Key (Tab), Leave);
               elsif W = "down" then Handle (Key (Down), Leave);
               elsif W = "up" then Handle (Key (Up), Leave);
               elsif W = "left" then Handle (Key (Left), Leave);
               elsif W = "right" then Handle (Key (Right), Leave);
               elsif W = "enter" then Handle (Key (Enter), Leave);
               elsif W = "home" then Handle (Key (Home), Leave);
               elsif W = "end" then Handle (Key (End_Key), Leave);
               elsif W = "pgup" then Handle (Key (Page_Up), Leave);
               elsif W = "pgdn" then Handle (Key (Page_Down), Leave);
               elsif W = "ctrl+b" then Handle (Key (Other, 'b', Ctrl => True), Leave);
               elsif W'Length > 6 and then W (W'First .. W'First + 5) = "click:" then
                  declare
                     Comma : Natural := 0;
                  begin
                     for K in W'Range loop
                        if W (K) = ',' then
                           Comma := K;
                        end if;
                     end loop;
                     Handle ((Kind => Button_Down, X => Integer'Value (W (W'First + 6 .. Comma - 1)),
                              Y => Integer'Value (W (Comma + 1 .. W'Last))), Leave);
                  end;
               elsif W /= "" then
                  raise Constraint_Error with "--keys: " & W & " is not known";
               end if;
            end;
            I := J + 1;
         end;
      end loop;
   end Play;

   Shot   : constant Natural := Option ("--shot");
   Frames : Natural := (if Option ("--frames") in 1 .. Argument_Count - 1
                        then Natural'Value (Argument (Option ("--frames") + 1)) else Natural'Last);
begin
   if Option ("--help") > 0 or else not Ada.Directories.Exists (Named) then
      Usage;
      return;
   end if;

   if Ada.Directories."=" (Ada.Directories.Kind (Named), Ada.Directories.Directory) then
      Lector.Tree.Load (Files, Named);
      In_Files := True;
      --  A folder's README, if it has one, is what to read first.
      for I in Files.Rows.First_Index .. Files.Rows.Last_Index loop
         if Files.Rows (I).Kind = Lector.Tree.File_Row
           and then To_Upper (Ada.Directories.Base_Name (Files.Rows (I).Path)) = "README"
         then
            Choose (I);
            exit;
         end if;
      end loop;
      Show_Files := True;
   else
      Open_Document (Named);
      Lector.Tree.Load (Files, Ada.Directories.Containing_Directory (Ada.Directories.Full_Name (Named)));
      Lector.Tree.Reveal (Files, To_String (Path));
   end if;
   if Option ("--point") in 1 .. Argument_Count - 2 then
      Pointer_X := Integer'Value (Argument (Option ("--point") + 1));
      Pointer_Y := Integer'Value (Argument (Option ("--point") + 2));
   end if;

   if Shot > 0 then
      if Shot = Argument_Count then
         Usage;
         return;
      end if;
      declare
         Sized : constant Boolean :=
           Shot + 3 <= Argument_Count and then Argument (Shot + 2) (1) in '0' .. '9';
         W     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 2)) else 1100);
         H     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 3)) else 1000);
      begin
         Prepare (P, 16);
         Step := Look (P).Regular.Line_Height;
         C.Resize (W, H);
         Screen;   --  where things are, for a click
         if Option ("--keys") in 1 .. Argument_Count - 1 then
            Play (Argument (Option ("--keys") + 1));
            Screen;
         end if;
         C.Save (Argument (Shot + 1));
      end;
      return;
   end if;

   declare
      Win   : Window;
      Size  : Natural := 0;
      Leave : Boolean := False;
   begin
      Open (Win, "Lector", 1100, 1000);
      while not Leave and then Frames > 0 loop
         declare
            Wanted : constant Positive := Positive (16.0 * Scale (Win));
         begin
            if Wanted /= Size then
               Size := Wanted;
               Prepare (P, Size);
               Step := Look (P).Regular.Line_Height;
            end if;
         end;
         declare
            Busy : Boolean;
         begin
            Lector.Pictures.Keep_Fetching (Busy);
            Fetch_Wait := Busy;
            if Lector.Pictures.Arrived /= Seen_Arrived then
               Seen_Arrived := Lector.Pictures.Arrived;
               Forget_Layout (P);   --  a picture came: lay the page out with it
            end if;
         end;
         Fit (Win, C);
         Lector.Pictures.Begin_Drawing;
         Screen;
         Show (Win, C);
         Frames := Frames - 1;
         declare
            Wait : constant Duration :=
              (if Frames < Natural'Last then 0.05
               else Duration'Min ((if Fetch_Wait then 0.25 else 60.0),
                                  Duration'Max (0.005, Lector.Pictures.Wake_In)));
            E : Event := Next (Win, Wait);
         begin
            while E.Kind /= Nothing and then not Leave loop
               Handle (E, Leave);
               E := Next (Win, 0.0);
            end loop;
         end;
      end loop;
   end;
end Lector.Main;
