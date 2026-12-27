--  A CommonMark document in a window. The wheel, the arrows, Page Up/Down,
--  Home and End scroll; Esc leaves.
--
--    lector FILE                      in a window
--    lector FILE --shot OUT.ppm [W H]  drawn without a display, saved
--    lector FILE --frames N           leave after N frames (a test)
with Ada.Command_Line;     use Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Fenestra.Geometry;    use Fenestra.Geometry;
with Libellus.Blocks;      use Libellus.Blocks;
with Tabula.Canvases;      use Tabula.Canvases;
with Tabula.Widgets;       use Tabula.Widgets;
with Tabula.Windows;       use Tabula.Windows;
with Lector.Pages;         use Lector.Pages;

procedure Lector.Main is

   function Read (Path : String) return String is
      package SIO renames Ada.Streams.Stream_IO;
      F    : SIO.File_Type;
      Size : constant Natural := Natural (Ada.Directories.Size (Path));
   begin
      return S : String (1 .. Size) do
         SIO.Open (F, SIO.In_File, Path);
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
      end return;
   end Read;

   type Document_Access is access Document;

   procedure Usage is
   begin
      Ada.Text_IO.Put_Line ("usage: lector FILE [--shot OUT.ppm [WIDTH HEIGHT]] [--frames N]");
      Set_Exit_Status (Failure);
   end Usage;

begin
   if Argument_Count < 1 or else not Ada.Directories.Exists (Argument (1)) then
      Usage;
      return;
   end if;

   declare
      Path   : constant String := Argument (1);
      Name   : constant String := Ada.Directories.Simple_Name (Path);
      Source : constant String := Read (Path);
      D      : constant Document_Access :=
        new Document (Max_Nodes => Node_Id (2 * Source'Length + 2), Max_Lines => Line_Id (Source'Length + 1));
      P      : Page;
      C      : Canvas;
      Scroll : Natural := 0;
      Shown  : Natural := 0;   --  the page's height on screen, for paging

      --  The note on the status bar: what this stage does not read yet.
      function Note return String
      is (case D.Result is
             when Parsed       => "Inline formatting (emphasis, links, code spans) is shown as written",
             when Out_Of_Nodes | Out_Of_Lines => "Only the start of the document fitted",
             when Too_Long     => "The document is too long to read");

      procedure Screen is
         Look : constant access Style := Lector.Pages.Look (P);
         Bars : constant Positive := Bar_Height (Look.all);
         All_Of : constant Rect := C.Bounds;
         Gap  : constant Positive := Tabula.Widgets.Gap (Look.all);
      begin
         C.Clear (Look.Look.Ground);
         if All_Of.Height <= 2 * Bars + 2 * Gap or else All_Of.Width <= 4 * Gap then
            return;   --  too small to show anything
         end if;
         Bar (Look.all, C, Take_Top (All_Of, Bars), "LECTOR", Name, Strong => True);
         declare
            Body_Area : constant Rect := (Gap, Bars + Gap, All_Of.Width - 2 * Gap, All_Of.Height - 2 * Bars - 2 * Gap);
            Bar_W     : constant Positive := Gap;
            Text_Area : constant Rect := (Body_Area.X, Body_Area.Y, Body_Area.Width - Bar_W - Gap / 2,
                                          Body_Area.Height);
         begin
            C.Fill (Text_Area, Look.Look.Surface);
            C.Frame (Text_Area, Look.Look.Line, Look.Unit);
            if Laid_Width (P) /= Text_Area.Width then
               Lay_Out (P, Source, D.all, Text_Area.Width);
            end if;
            Shown := Text_Area.Height;
            Scroll := Natural'Min (Scroll, Natural'Max (0, Height (P) - Shown));
            Draw (P, C, Inner (Text_Area, Look.Unit), Scroll);
            Scrollbar (Look.all, C, (Text_Area.X + Text_Area.Width + Gap / 2, Body_Area.Y, Bar_W, Body_Area.Height),
                       Height (P), Shown, Scroll);
         end;
         --  Last, when the page's height is known.
         Bar (Look.all, C, (0, All_Of.Height - Bars, All_Of.Width, Bars), Note,
              (if Height (P) > Shown
               then Natural'Image (100 * Natural'Min (Height (P), Scroll + Shown) / Height (P)) & "%" else ""));
      end Screen;

      procedure Move (By : Integer) is
      begin
         Scroll := Natural'Max (0, Scroll + By);   --  Screen keeps it within the page
      end Move;

      function Option (Name : String) return Natural is
      begin
         for I in 2 .. Argument_Count loop
            if Argument (I) = Name then
               return I;
            end if;
         end loop;
         return 0;
      end Option;

      Shot   : constant Natural := Option ("--shot");
      Frames : Natural := (if Option ("--frames") in 1 .. Argument_Count - 1
                           then Natural'Value (Argument (Option ("--frames") + 1)) else Natural'Last);
   begin
      Parse (Source, D.all);

      if Shot > 0 then
         if Shot = Argument_Count then
            Usage;
            return;
         end if;
         declare
            Sized : constant Boolean := Shot + 3 <= Argument_Count;
            W     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 2)) else 900);
            H     : constant Positive := (if Sized then Positive'Value (Argument (Shot + 3)) else 1000);
         begin
            Prepare (P, 16);
            C.Resize (W, H);
            Screen;
            C.Save (Argument (Shot + 1));
         end;
         return;
      end if;

      declare
         Win   : Window;
         Size  : Natural := 0;
         Leave : Boolean := False;
         Step  : Natural := 0;   --  one line of text, for the arrows and the wheel
      begin
         Open (Win, "Lector: " & Name, 900, 1000);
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
            Fit (Win, C);
            Screen;
            Show (Win, C);
            Frames := Frames - 1;
            declare
               E : Event := Next (Win, (if Frames < Natural'Last then 0.05 else 60.0));
            begin
               while E.Kind /= Nothing and then not Leave loop
                  case E.Kind is
                     when Close => Leave := True;
                     when Wheel => Move (-Integer (E.Up_By * 3.0 * Float (Step)));
                     when Key_Press =>
                        case E.Pressed is
                           when Escape    => Leave := True;
                           when Up        => Move (-Step);
                           when Down      => Move (Step);
                           when Page_Up   => Move (-(Shown * 9 / 10));
                           when Page_Down => Move (Shown * 9 / 10);
                           when Home      => Scroll := 0;
                           when End_Key   => Scroll := Natural'Last / 2;
                           when others    => null;
                        end case;
                     when others => null;
                  end case;
                  E := Next (Win, 0.0);
               end loop;
            end;
         end loop;
      end;
   end;
end Lector.Main;
