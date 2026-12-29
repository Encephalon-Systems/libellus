with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Containers.Indefinite_Vectors;
with Ada.Directories;
with Ada.Characters.Handling;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;
with Pictura;
with Pictura.JPEG;
with Pictura.PNG;
with Pictura.TIFF;
with Nuntius.Client;

package body Lector.Pictures is

   use type Pictura.Status;
   use type Pictura.Byte;
   use type Ada.Directories.File_Kind;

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


   package Job_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);
   package Held_Maps is new Ada.Containers.Indefinite_Hashed_Maps (String, Bytes_Access, Ada.Strings.Hash, "=");

   --  Fetched pictures, as they came (encoded), held in memory while the
   --  document is open, as a browser holds them: decoded again for a new
   --  width, never written to the disk.
   Fetched : Held_Maps.Map;

   --  What is to be fetched, and what came of it; shared with Fetcher.
   protected Queue is
      procedure Put (Address : String);
      procedure Take (Address : out Ada.Strings.Unbounded.Unbounded_String; Got : out Boolean);
      procedure Finished (Address : String; Data : Bytes_Access);   --  null if it failed
      procedure Claim (Address : String; Data : out Bytes_Access);   --  null if not here
      procedure Forget;
      function Waiting return Boolean;
      function Busy return Boolean;
      function Seen (Address : String) return Boolean;   --  queued, coming, or ended
      function Failed (Address : String) return Boolean;
      function Ended return Natural;
   private
      Jobs      : Job_Vectors.Vector;
      In_Flight : Natural := 0;
      Met, Bad  : String_Sets.Set;
      Flying    : String_Sets.Set;
      Held      : Held_Maps.Map;     --  fetched, in memory, not yet decoded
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
            Flying.Include (Ada.Strings.Unbounded.To_String (Address));
         end if;
      end Take;

      procedure Finished (Address : String; Data : Bytes_Access) is
         Old : Bytes_Access;
      begin
         In_Flight := In_Flight - 1;
         Flying.Exclude (Address);
         Done := Done + 1;
         if Data = null then
            Bad.Include (Address);
         elsif not Met.Contains (Address) then
            Old := Data;   --  forgotten while it came
            Free (Old);
         else
            if Held.Contains (Address) then
               Old := Held.Element (Address);
               Free (Old);
            end if;
            Held.Include (Address, Data);
         end if;
      end Finished;

      procedure Claim (Address : String; Data : out Bytes_Access) is
      begin
         Data := null;
         if Held.Contains (Address) then
            Data := Held.Element (Address);
            Held.Delete (Address);
         end if;
      end Claim;

      procedure Forget is
      begin
         for Data of Held loop
            declare
               Old : Bytes_Access := Data;
            begin
               Free (Old);
            end;
         end loop;
         Held.Clear;
         Jobs.Clear;
         Met.Clear;
         Bad.Clear;
      end Forget;

      function Waiting return Boolean is (not Jobs.Is_Empty);
      function Busy return Boolean is (not Jobs.Is_Empty or else In_Flight > 0);
      function Seen (Address : String) return Boolean is (Met.Contains (Address));
      function Failed (Address : String) return Boolean is (Bad.Contains (Address));
      function Ended return Natural is (Done);
   end Queue;

   --  One picture from the web into memory, by Nuntius: HTTPS only
   --  (redirects too), Max_File bytes and 30 seconds at most; null if it
   --  did not come whole. Nothing is written to the disk.
   function Fetch (Address : String) return Bytes_Access is
      Answer : Nuntius.Client.Result;
      Data   : Nuntius.Client.Bytes;
      Copy   : Bytes_Access;
      use type Nuntius.Client.Outcome;
      use type Nuntius.Client.Bytes;
   begin
      Nuntius.Client.Get (Address, Max_File, 30.0, Answer, Data);
      if Answer.What /= Nuntius.Client.Fetched or else Data = null or else Data'Length = 0 then
         Nuntius.Client.Free (Data);
         return null;
      end if;
      Copy := new Pictura.Byte_Array (0 .. Data'Length - 1);
      for I in Copy'Range loop
         Copy (I) := Pictura.Byte (Data (Data'First + I));
      end loop;
      Nuntius.Client.Free (Data);
      return Copy;
   exception
      when others =>
         Nuntius.Client.Free (Data);
         Free (Copy);
         return null;
   end Fetch;

   --  Fetches, one at a time, while the program goes on.
   task Fetcher is
      entry Wake;
   end Fetcher;

   task body Fetcher is
      Address : Ada.Strings.Unbounded.Unbounded_String;
      Got     : Boolean;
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
            declare
               Name : constant String := Ada.Strings.Unbounded.To_String (Address);
            begin
               Queue.Finished (Name, Fetch (Name));
            end;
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

   --  A PNG or JPEG held whole in Data as RGBA, 8 bits a sample.
   procedure Decode_Data (Data : Pictura.Byte_Array; Pixels : out Bytes_Access; Width, Height : out Natural;
                          Result : out Pictura.Status) is
   begin
      Pixels := null;
      Width := 0;
      Height := 0;
      Result := Pictura.Malformed;
      if Data'Length < 4 then
         return;
      end if;
      if Data (Data'First) = 16#FF# and then Data (Data'First + 1) = 16#D8# then
         declare
            H : Pictura.JPEG.Header;
            type Coefficients_Access is access Pictura.JPEG.Coefficient_Array;
            procedure Free is
              new Ada.Unchecked_Deallocation (Pictura.JPEG.Coefficient_Array, Coefficients_Access);
         begin
            Pictura.JPEG.Read_Header (Data, H, Result);
            if Result = Pictura.Ok then
               declare
                  Coefs  : Coefficients_Access :=
                    new Pictura.JPEG.Coefficient_Array (0 .. Pictura.JPEG.Coefficient_Count (H) - 1);
                  Planes : Bytes_Access := new Pictura.Byte_Array (0 .. Pictura.JPEG.Plane_Size (H) - 1);
               begin
                  Pixels := new Pictura.Byte_Array (0 .. Pictura.JPEG.Image_Size (H) - 1);
                  Pictura.JPEG.Decode (Data, Coefs.all, Planes.all, Pixels.all, H, Result);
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
            Pictura.PNG.Read_Header (Data, H, Result);
            if Result = Pictura.Ok then
               declare
                  Scratch : Bytes_Access := new Pictura.Byte_Array (0 .. Pictura.PNG.Scratch_Size (H) - 1);
               begin
                  Pixels := new Pictura.Byte_Array (0 .. Pictura.PNG.Image_Size (H) - 1);
                  Pictura.PNG.Decode (Data, Scratch.all, Pixels.all, H, Result);
                  Free (Scratch);
                  Width := H.Width;
                  Height := H.Height;
               end;
            end if;
         end;
      end if;
   end Decode_Data;

   --  A TIFF from S, a strip or tile at a time.
   generic
      type Source (<>) is limited private;
      with package T is new Pictura.TIFF (Source => Source, others => <>);
   procedure Decode_TIFF (S : in out Source; Pixels : out Bytes_Access; Width, Height : out Natural;
                          Result : out Pictura.Status);

   procedure Decode_TIFF (S : in out Source; Pixels : out Bytes_Access; Width, Height : out Natural;
                          Result : out Pictura.Status) is
   begin
      Pixels := null;
      Width := 0;
      Height := 0;
      Result := Pictura.Malformed;
      declare
         P : T.Page;
         Compressed_Size, Block_Size : Natural := 0;
      begin
         T.Read_Page (S, 0, P, Result);
         if Result = Pictura.Ok and then Long_Long_Integer (P.Width) * Long_Long_Integer (P.Height) > Max_Pixels
         then
            Result := Pictura.Too_Large;
         end if;
         if Result = Pictura.Ok then
            T.Buffer_Sizes (S, P, 0, 0, P.Width, P.Height, Compressed_Size, Block_Size, Result);
         end if;
         if Result = Pictura.Ok then
            declare
               Compressed : Bytes_Access := new Pictura.Byte_Array (0 .. Natural'Max (1, Compressed_Size) - 1);
               Block      : Bytes_Access := new Pictura.Byte_Array (0 .. Natural'Max (1, Block_Size) - 1);
            begin
               Pixels := new Pictura.Byte_Array (0 .. 4 * P.Width * P.Height - 1);
               T.Decode_Region (S, P, 0, 0, P.Width, P.Height, T.Eight,
                                        Compressed.all, Block.all, Pixels.all, Result);
               Free (Compressed);
               Free (Block);
               Width := P.Width;
               Height := P.Height;
            end;
         end if;
      end;
   end Decode_TIFF;

   procedure Disk_Decode is new Decode_TIFF (Disk, Disk_TIFF);

   --  A picture held in memory, read as a TIFF is read from a file.
   type Memory is record
      Data : Bytes_Access;
   end record;

   procedure Read_At (M : in out Memory; Offset : Long_Long_Integer; Into : out Pictura.Byte_Array;
                      Got : out Natural) is
   begin
      Into := [others => 0];
      Got := 0;
      if Offset < 0 or else Offset >= Long_Long_Integer (M.Data'Length) or else Into'Length = 0 then
         return;
      end if;
      Got := Natural (Long_Long_Integer'Min (Long_Long_Integer (Into'Length),
                                             Long_Long_Integer (M.Data'Length) - Offset));
      Into (Into'First .. Into'First + Got - 1) :=
        M.Data (M.Data'First + Natural (Offset) .. M.Data'First + Natural (Offset) + Got - 1);
   end Read_At;

   package Memory_TIFF is new Pictura.TIFF (Memory, Read_At);
   procedure Memory_Decode is new Decode_TIFF (Memory, Memory_TIFF);

   function Is_TIFF (Head : Pictura.Byte_Array) return Boolean is
     (Head'Length >= 2
      and then ((Head (Head'First) = 73 and then Head (Head'First + 1) = 73)
                or else (Head (Head'First) = 77 and then Head (Head'First + 1) = 77)));

   --  Any picture held whole in memory (a fetched one) as RGBA; null when
   --  it cannot be read.
   procedure Decode_Held (Data : Bytes_Access; Pixels : out Bytes_Access; Width, Height : out Natural) is
      Result : Pictura.Status;
   begin
      if Is_TIFF (Data.all) then
         declare
            M : Memory := (Data => Data);
         begin
            Memory_Decode (M, Pixels, Width, Height, Result);
         end;
      else
         Decode_Data (Data.all, Pixels, Width, Height, Result);
      end if;
      if Result /= Pictura.Ok then
         Free (Pixels);
         Width := 0;
         Height := 0;
      end if;
   exception
      when Storage_Error =>
         Free (Pixels);
         Width := 0;
         Height := 0;
   end Decode_Held;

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
         if Is_TIFF (Head) then
            Disk_Decode (S, Pixels, Width, Height, Result);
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
               Decode_Data (Data.all, Pixels, Width, Height, Result);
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
        (if Is_Local (Address) then Path_Of (Folder, Address) elsif Is_Web (Address) then Address else "");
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
      elsif Is_Web (Address) and then not Fetched.Contains (Address) and then not Known.Contains (Path) then
         --  Not here yet: fetched into memory in the background.
         declare
            Held : Bytes_Access;
         begin
            Queue.Claim (Address, Held);
            if Held /= null then
               Fetched.Insert (Address, Held);
            else
               if not Queue.Seen (Address) then
                  Queue.Put (Address);
                  Keep_Fetching (Busy);
               elsif Queue.Failed (Address) then
                  Known.Include (Path, (others => <>));   --  it could not be fetched
               end if;
               return;   --  for now, its description
            end if;
         end;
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
      if Is_Web (Address) then
         Decode_Held (Fetched.Element (Address), Full, F.Width, F.Height);
      else
         Decode (Path, Full, F.Width, F.Height);
      end if;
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

   procedure Free is new Ada.Unchecked_Deallocation (Coverage, Coverage_Access);

   --  A new document: fetching is off again, and what the web gave the
   --  last one leaves memory.
   procedure Forget_Web is
      Gone : String_Sets.Set;
   begin
      Allowed := False;
      Asked.Clear;
      Queue.Forget;
      for Data of Fetched loop
         declare
            Old : Bytes_Access := Data;
         begin
            Free (Old);
         end;
      end loop;
      Fetched.Clear;
      for C in Known.Iterate loop
         if Is_Web (Fact_Maps.Key (C)) then
            Gone.Include (Fact_Maps.Key (C));
         end if;
      end loop;
      for Name of Gone loop
         Known.Delete (Name);
      end loop;
      Gone.Clear;
      for C in Kept.Iterate loop
         declare
            K : constant String := Scaled_Maps.Key (C);
            Colon : Natural := 0;
         begin
            for I in K'Range loop
               if K (I) = ':' then
                  Colon := I;
                  exit;
               end if;
            end loop;
            if Is_Web (K (Colon + 1 .. K'Last)) then
               Gone.Include (K);
            end if;
         end;
      end loop;
      for K of Gone loop
         declare
            Old : Coverage_Access := Kept.Element (K).Pixels;
         begin
            Free (Old);
            Kept.Delete (K);
         end;
      end loop;
   end Forget_Web;

   procedure Draw (C : in out Tabula.Canvases.Canvas; X, Y : Integer; Folder, Address : String; W : Positive) is
      Path : constant String :=
        (if Is_Local (Address) then Path_Of (Folder, Address) elsif Is_Web (Address) then Address else "");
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
