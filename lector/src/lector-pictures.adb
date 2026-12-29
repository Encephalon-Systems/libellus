with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Containers.Indefinite_Vectors;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Characters.Handling;
with GNAT.OS_Lib;
with GNAT.SHA256;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;
with Pictura;
with Pictura.JPEG;
with Pictura.PNG;
with Pictura.TIFF;

package body Lector.Pictures is

   use type Pictura.Status;
   use type Pictura.Byte;
   use type Ada.Directories.File_Kind;
   use type Ada.Directories.File_Size;

   subtype Coverage is Tabula.Canvases.Coverage;
   type Coverage_Access is access Coverage;
   type Bytes_Access is access Pictura.Byte_Array;
   procedure Free is new Ada.Unchecked_Deallocation (Pictura.Byte_Array, Bytes_Access);

   --  What a file is, once read: its own size, or that it cannot be read.
   type Facts is record
      Ok            : Boolean := False;
      Width, Height : Natural := 0;
   end record;
   package Fact_Maps is new Ada.Containers.Indefinite_Hashed_Maps (String, Facts, Ada.Strings.Hash, "=");

   --  A picture scaled to a width, under "width:path".
   type Scaled is record
      Width, Height : Natural := 0;
      Pixels        : Coverage_Access;
   end record;
   package Scaled_Maps is new Ada.Containers.Indefinite_Hashed_Maps (String, Scaled, Ada.Strings.Hash, "=");

   Known : Fact_Maps.Map;
   Kept  : Scaled_Maps.Map;

   function Is_Local (Address : String) return Boolean is
   begin
      if Address'Length = 0 or else (Address'Length >= 2 and then Address (Address'First .. Address'First + 1) = "//")
      then
         return False;
      end if;
      --  A scheme: letters, digits, +, - or . then ':' before any '/'.
      for I in Address'Range loop
         exit when Address (I) in '/' | '?' | '#';
         if Address (I) = ':' then
            return False;
         end if;
      end loop;
      return True;
   end Is_Local;

   ------------------------------------------------------------ the web

   function Is_Web (Address : String) return Boolean is
     (Address'Length > 8
      and then Ada.Characters.Handling.To_Lower (Address (Address'First .. Address'First + 7)) = "https://"
      and then (for all C of Address => C > ' ' and then C /= Character'Val (127)));

   package String_Sets is new Ada.Containers.Indefinite_Hashed_Sets (String, Ada.Strings.Hash, "=");

   Allowed : Boolean := False;
   Asked   : String_Sets.Set;   --  web pictures met while fetching was off

   procedure Allow_Web (Yes : Boolean) is
   begin
      Allowed := Yes;
   end Allow_Web;

   function Web_Allowed return Boolean is (Allowed);
   function Web_Asked return Natural is (Natural (Asked.Length));

   procedure Forget_Web is
   begin
      Allowed := False;
      Asked.Clear;
   end Forget_Web;

   --  Where fetched pictures are kept: the user's cache folder.
   function Cache_Folder return String is
      use Ada.Environment_Variables;
   begin
      if Exists ("XDG_CACHE_HOME") and then Value ("XDG_CACHE_HOME") /= "" then
         return Value ("XDG_CACHE_HOME") & "/libellus/pictures/";
      elsif Exists ("HOME") then
         return Value ("HOME") & "/.cache/libellus/pictures/";
      else
         return "";
      end if;
   end Cache_Folder;

   --  The file a web picture is kept in: named by its address's SHA-256.
   function Web_File (Address : String) return String is
     (if Cache_Folder = "" then "" else Cache_Folder & GNAT.SHA256.Digest (Address));

   package Job_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   --  What is to be fetched, and what came of it; shared with Fetcher.
   protected Queue is
      procedure Put (Address : String);
      procedure Take (Address : out Ada.Strings.Unbounded.Unbounded_String; Got : out Boolean);
      procedure Finished (Address : String; Ok : Boolean);
      function Waiting return Boolean;
      function Busy return Boolean;
      function Seen (Address : String) return Boolean;   --  queued, coming, or ended
      function Failed (Address : String) return Boolean;
      function Ended return Natural;
   private
      Jobs      : Job_Vectors.Vector;
      In_Flight : Natural := 0;
      Met, Bad  : String_Sets.Set;
      Done      : Natural := 0;
   end Queue;

   protected body Queue is
      procedure Put (Address : String) is
      begin
         if not Met.Contains (Address) then
            Met.Insert (Address);
            Jobs.Append (Address);
         end if;
      end Put;

      procedure Take (Address : out Ada.Strings.Unbounded.Unbounded_String; Got : out Boolean) is
      begin
         Got := not Jobs.Is_Empty;
         if Got then
            Address := Ada.Strings.Unbounded.To_Unbounded_String (Jobs.First_Element);
            Jobs.Delete_First;
            In_Flight := In_Flight + 1;
         end if;
      end Take;

      procedure Finished (Address : String; Ok : Boolean) is
      begin
         In_Flight := In_Flight - 1;
         Done := Done + 1;
         if not Ok then
            Bad.Include (Address);
         end if;
      end Finished;

      function Waiting return Boolean is (not Jobs.Is_Empty);
      function Busy return Boolean is (not Jobs.Is_Empty or else In_Flight > 0);
      function Seen (Address : String) return Boolean is (Met.Contains (Address));
      function Failed (Address : String) return Boolean is (Bad.Contains (Address));
      function Ended return Natural is (Done);
   end Queue;

   --  One picture from the web into its file, by curl: no shell, HTTPS
   --  only (redirects too), Max_File bytes and 30 seconds at most. Written
   --  aside and renamed when whole, so a half file is never read.
   procedure Fetch (Address : String; Ok : out Boolean) is
      use GNAT.OS_Lib;
      File : constant String := Web_File (Address);
      Part : constant String := File & ".part";
      Curl : String_Access := Locate_Exec_On_Path ("curl");
      Max_Bytes : constant String := Natural'Image (Max_File);   --  " 67108864": its space is cut
      Args : Argument_List :=
        [new String'("--silent"), new String'("--fail"), new String'("--globoff"),
         new String'("--location"), new String'("--max-redirs"), new String'("5"),
         new String'("--proto"), new String'("=https"), new String'("--proto-redir"), new String'("=https"),
         new String'("--max-filesize"), new String'(Max_Bytes (Max_Bytes'First + 1 .. Max_Bytes'Last)),
         new String'("--max-time"), new String'("30"),
         new String'("--output"), new String'(Part), new String'(Address)];
   begin
      Ok := False;
      if Curl /= null and then File /= "" then
         Ada.Directories.Create_Path (Cache_Folder);
         Spawn (Curl.all, Args, Ok);
         if Ok and then Ada.Directories.Exists (Part) and then Ada.Directories.Size (Part) > 0 then
            if Ada.Directories.Exists (File) then
               Ada.Directories.Delete_File (File);
            end if;
            Ada.Directories.Rename (Part, File);
         else
            Ok := False;
            if Ada.Directories.Exists (Part) then
               Ada.Directories.Delete_File (Part);
            end if;
         end if;
      end if;
      Free (Curl);
      for A of Args loop
         Free (A);
      end loop;
   exception
      when others =>
         Ok := False;
         Free (Curl);
         for A of Args loop
            Free (A);
         end loop;
   end Fetch;

   --  Fetches, one at a time, while the program goes on.
   task Fetcher is
      entry Wake;
   end Fetcher;

   task body Fetcher is
      Address : Ada.Strings.Unbounded.Unbounded_String;
      Got, Ok : Boolean;
   begin
      loop
         select
            accept Wake;
         or
            terminate;
         end select;
         loop
            Queue.Take (Address, Got);
            exit when not Got;
            Fetch (Ada.Strings.Unbounded.To_String (Address), Ok);
            Queue.Finished (Ada.Strings.Unbounded.To_String (Address), Ok);
         end loop;
      end loop;
   end Fetcher;

   procedure Keep_Fetching (Busy : out Boolean) is
   begin
      if Queue.Waiting then
         select
            Fetcher.Wake;
         else
            null;   --  it is fetching: it takes the rest when done
         end select;
      end if;
      Busy := Queue.Busy;
   end Keep_Fetching;

   function Arrived return Natural is (Queue.Ended);

   --  The file Address names: %XX read, relative to Folder unless absolute.
   function Path_Of (Folder, Address : String) return String is
      function Hex (C : Character) return Natural is
        (case C is
            when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
            when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
            when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
            when others => 16);
      Plain : String (1 .. Address'Length);
      Last  : Natural := 0;
      I     : Positive := Address'First;
   begin
      while I <= Address'Last loop
         exit when Address (I) in '?' | '#';
         if Address (I) = '%' and then I + 2 <= Address'Last
           and then Hex (Address (I + 1)) < 16 and then Hex (Address (I + 2)) < 16
         then
            Last := Last + 1;
            Plain (Last) := Character'Val (16 * Hex (Address (I + 1)) + Hex (Address (I + 2)));
            I := I + 3;
         else
            Last := Last + 1;
            Plain (Last) := Address (I);
            I := I + 1;
         end if;
      end loop;
      return (if Last >= 1 and then Plain (1) = '/' then Plain (1 .. Last) else Folder & Plain (1 .. Last));
   end Path_Of;

   ------------------------------------------------------------------ decoding

   type Disk is limited record
      File : Ada.Streams.Stream_IO.File_Type;
      Size : Long_Long_Integer := 0;
   end record;

   procedure Read_At (S : in out Disk; Offset : Long_Long_Integer; Into : out Pictura.Byte_Array; Got : out Natural) is
      package SIO renames Ada.Streams.Stream_IO;
   begin
      Into := [others => 0];
      Got := 0;
      if Offset < 0 or else Offset >= S.Size or else Into'Length = 0 then
         return;
      end if;
      Got := Natural (Long_Long_Integer'Min (Long_Long_Integer (Into'Length), S.Size - Offset));
      SIO.Set_Index (S.File, SIO.Positive_Count (Offset + 1));
      Pictura.Byte_Array'Read (SIO.Stream (S.File), Into (Into'First .. Into'First + Got - 1));
   end Read_At;

   package Disk_TIFF is new Pictura.TIFF (Disk, Read_At);

   Max_Pixels : constant := 2**26;

   --  The whole picture at Path as RGBA, 8 bits a sample; null when it
   --  cannot be read.
   procedure Decode (Path : String; Pixels : out Bytes_Access; Width, Height : out Natural) is
      package SIO renames Ada.Streams.Stream_IO;
      Size   : Long_Long_Integer;
      Result : Pictura.Status := Pictura.Malformed;
      Head   : Pictura.Byte_Array (0 .. 3) := [others => 0];
   begin
      Pixels := null;
      Width := 0;
      Height := 0;
      if not Ada.Directories.Exists (Path)
        or else Ada.Directories.Kind (Path) /= Ada.Directories.Ordinary_File
      then
         return;
      end if;
      Size := Long_Long_Integer (Ada.Directories.Size (Path));
      if Size < 4 or else Size > Max_File then
         return;
      end if;
      declare
         S : Disk;
      begin
         SIO.Open (S.File, SIO.In_File, Path);
         S.Size := Size;
         Pictura.Byte_Array'Read (SIO.Stream (S.File), Head);
         if (Head (0) = 73 and then Head (1) = 73) or else (Head (0) = 77 and then Head (1) = 77) then
            --  TIFF: read from the file a strip or tile at a time.
            declare
               P : Disk_TIFF.Page;
               Compressed_Size, Block_Size : Natural := 0;
            begin
               Disk_TIFF.Read_Page (S, 0, P, Result);
               if Result = Pictura.Ok and then Long_Long_Integer (P.Width) * Long_Long_Integer (P.Height) > Max_Pixels
               then
                  Result := Pictura.Too_Large;
               end if;
               if Result = Pictura.Ok then
                  Disk_TIFF.Buffer_Sizes (S, P, 0, 0, P.Width, P.Height, Compressed_Size, Block_Size, Result);
               end if;
               if Result = Pictura.Ok then
                  declare
                     Compressed : Bytes_Access := new Pictura.Byte_Array (0 .. Natural'Max (1, Compressed_Size) - 1);
                     Block      : Bytes_Access := new Pictura.Byte_Array (0 .. Natural'Max (1, Block_Size) - 1);
                  begin
                     Pixels := new Pictura.Byte_Array (0 .. 4 * P.Width * P.Height - 1);
                     Disk_TIFF.Decode_Region (S, P, 0, 0, P.Width, P.Height, Disk_TIFF.Eight,
                                              Compressed.all, Block.all, Pixels.all, Result);
                     Free (Compressed);
                     Free (Block);
                     Width := P.Width;
                     Height := P.Height;
                  end;
               end if;
            end;
            SIO.Close (S.File);
         else
            SIO.Close (S.File);
            declare
               F    : SIO.File_Type;
               Data : Bytes_Access := new Pictura.Byte_Array (0 .. Natural (Size) - 1);
            begin
               SIO.Open (F, SIO.In_File, Path);
               Pictura.Byte_Array'Read (SIO.Stream (F), Data.all);
               SIO.Close (F);
               if Data (0) = 16#FF# and then Data (1) = 16#D8# then
                  declare
                     H : Pictura.JPEG.Header;
                     type Coefficients_Access is access Pictura.JPEG.Coefficient_Array;
                     procedure Free is
                       new Ada.Unchecked_Deallocation (Pictura.JPEG.Coefficient_Array, Coefficients_Access);
                  begin
                     Pictura.JPEG.Read_Header (Data.all, H, Result);
                     if Result = Pictura.Ok then
                        declare
                           Coefs  : Coefficients_Access :=
                             new Pictura.JPEG.Coefficient_Array (0 .. Pictura.JPEG.Coefficient_Count (H) - 1);
                           Planes : Bytes_Access := new Pictura.Byte_Array (0 .. Pictura.JPEG.Plane_Size (H) - 1);
                        begin
                           Pixels := new Pictura.Byte_Array (0 .. Pictura.JPEG.Image_Size (H) - 1);
                           Pictura.JPEG.Decode (Data.all, Coefs.all, Planes.all, Pixels.all, H, Result);
                           Free (Coefs);
                           Free (Planes);
                           Width := H.Width;
                           Height := H.Height;
                        end;
                     end if;
                  end;
               else
                  declare
                     H : Pictura.PNG.Header;
                  begin
                     Pictura.PNG.Read_Header (Data.all, H, Result);
                     if Result = Pictura.Ok then
                        declare
                           Scratch : Bytes_Access := new Pictura.Byte_Array (0 .. Pictura.PNG.Scratch_Size (H) - 1);
                        begin
                           Pixels := new Pictura.Byte_Array (0 .. Pictura.PNG.Image_Size (H) - 1);
                           Pictura.PNG.Decode (Data.all, Scratch.all, Pixels.all, H, Result);
                           Free (Scratch);
                           Width := H.Width;
                           Height := H.Height;
                        end;
                     end if;
                  end;
               end if;
               Free (Data);
            end;
         end if;
      end;
      if Result /= Pictura.Ok then
         Free (Pixels);
         Width := 0;
         Height := 0;
      end if;
   exception
      when SIO.Name_Error | SIO.Use_Error | SIO.End_Error | SIO.Device_Error | SIO.Data_Error
         | Storage_Error =>
         Free (Pixels);
         Width := 0;
         Height := 0;
   end Decode;

   --  Source (SW by SH) scaled to TW by TH, each pixel the average of the
   --  source pixels it covers, weighted by their alpha.
   function Scale (Source : Pictura.Byte_Array; SW, SH, TW, TH : Positive) return Coverage_Access is
      Result : constant Coverage_Access := new Coverage (0 .. 4 * TW * TH - 1);
   begin
      for TY in 0 .. TH - 1 loop
         declare
            Y0 : constant Natural := TY * SH / TH;
            Y1 : constant Natural := Natural'Max (Y0 + 1, (TY + 1) * SH / TH);
         begin
            for TX in 0 .. TW - 1 loop
               declare
                  X0 : constant Natural := TX * SW / TW;
                  X1 : constant Natural := Natural'Max (X0 + 1, (TX + 1) * SW / TW);
                  R, G, B, A : Long_Long_Integer := 0;
                  Count      : constant Long_Long_Integer := Long_Long_Integer ((Y1 - Y0) * (X1 - X0));
                  O          : constant Natural := 4 * (TY * TW + TX);
               begin
                  for Y in Y0 .. Y1 - 1 loop
                     for X in X0 .. X1 - 1 loop
                        declare
                           I     : constant Natural := Source'First + 4 * (Y * SW + X);
                           Alpha : constant Long_Long_Integer := Long_Long_Integer (Source (I + 3));
                        begin
                           R := R + Long_Long_Integer (Source (I)) * Alpha;
                           G := G + Long_Long_Integer (Source (I + 1)) * Alpha;
                           B := B + Long_Long_Integer (Source (I + 2)) * Alpha;
                           A := A + Alpha;
                        end;
                     end loop;
                  end loop;
                  if A = 0 then
                     Result (O .. O + 3) := [others => 0];
                  else
                     Result (O)     := Tabula.Byte ((R + A / 2) / A);
                     Result (O + 1) := Tabula.Byte ((G + A / 2) / A);
                     Result (O + 2) := Tabula.Byte ((B + A / 2) / A);
                     Result (O + 3) := Tabula.Byte ((A + Count / 2) / Count);
                  end if;
               end;
            end loop;
         end;
      end loop;
      return Result;
   end Scale;

   --  The height that keeps F's proportions at width W.
   function Fitted_Height (F : Facts; W : Natural) return Natural is
     (Natural'Max (1, Natural ((Long_Long_Integer (F.Height) * Long_Long_Integer (W) + Long_Long_Integer (F.Width) / 2)
                               / Long_Long_Integer (F.Width))));

   function Key (Width : Natural; Path : String) return String is (Natural'Image (Width) & ":" & Path);

   procedure Load
     (Folder, Address : String; Width : Positive; W, H : out Natural; Ok : out Boolean)
   is
      Path : constant String :=
        (if Is_Local (Address) then Path_Of (Folder, Address) elsif Is_Web (Address) then Web_File (Address) else "");
      Full : Bytes_Access;
      F    : Facts;
      Busy : Boolean;
   begin
      W := 0;
      H := 0;
      Ok := False;
      if Path = "" then
         return;
      elsif Is_Web (Address) and then not Allowed then
         Asked.Include (Address);   --  even if fetched before: off is off
         return;
      elsif Is_Web (Address) and then not Ada.Directories.Exists (Path) then
         if not Queue.Seen (Address) then
            Queue.Put (Address);
            Keep_Fetching (Busy);
         end if;
         return;   --  for now, its description
      end if;
      if Known.Contains (Path) then
         F := Known.Element (Path);
         if not F.Ok then
            return;
         end if;
         W := Natural'Min (Width, F.Width);
         H := Fitted_Height (F, W);
         if Kept.Contains (Key (W, Path)) then
            Ok := True;
            return;
         end if;
      end if;
      Decode (Path, Full, F.Width, F.Height);
      F.Ok := Full /= null and then F.Width >= 1 and then F.Height >= 1;
      Known.Include (Path, F);
      if not F.Ok then
         Free (Full);
         W := 0;
         H := 0;
         return;
      end if;
      W := Natural'Min (Width, F.Width);
      H := Fitted_Height (F, W);
      Kept.Include (Key (W, Path), (W, H, Scale (Full.all, F.Width, F.Height, W, H)));
      Free (Full);
      Ok := True;
   end Load;

   procedure Draw (C : in out Tabula.Canvases.Canvas; X, Y : Integer; Folder, Address : String; W : Positive) is
      Path : constant String :=
        (if Is_Local (Address) then Path_Of (Folder, Address) elsif Is_Web (Address) then Web_File (Address) else "");
      K    : constant String := Key (W, Path);
   begin
      if Path /= "" and then (Allowed or else not Is_Web (Address)) and then Kept.Contains (K) then
         declare
            S : constant Scaled := Kept.Element (K);
         begin
            Tabula.Canvases.Blend_Pixels (C, X, Y, S.Width, S.Height, S.Pixels.all);
         end;
      end if;
   end Draw;

end Lector.Pictures;
