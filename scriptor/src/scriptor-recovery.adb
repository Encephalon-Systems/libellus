with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with GNAT.OS_Lib;
with Interfaces;            use Interfaces;
with Interfaces.C;

package body Scriptor.Recovery is

   package SIO renames Ada.Streams.Stream_IO;
   package Env renames Ada.Environment_Variables;

   Magic     : constant String := "scriptor recovery 1";
   LF        : constant Character := ASCII.LF;
   Largest   : constant := 64 * 1024 * 1024;   --  a copy longer is not one of ours

   --  chmod(2), for copies and folders only their owner may read.
   function C_Chmod (Path : Interfaces.C.char_array; Mode : Interfaces.C.int) return Interfaces.C.int
   with Import, Convention => C, External_Name => "chmod";

   procedure Owner_Only (Path : String; Folder : Boolean) is
      Result : Interfaces.C.int;
   begin
      Result := C_Chmod (Interfaces.C.To_C (Path), (if Folder then 8#700# else 8#600#));
      pragma Unreferenced (Result);   --  a folder that refuses it still keeps the work
   end Owner_Only;

   function State_Folder return String is
      function From_Env (Name : String) return String
      is (if Env.Exists (Name) then Env.Value (Name) else "");
      Own   : constant String := From_Env ("SCRIPTOR_STATE");
      XDG   : constant String := From_Env ("XDG_STATE_HOME");
      Home  : constant String := From_Env ("HOME");
      Where : constant String :=
        (if Own /= "" then Own
         elsif XDG /= "" then XDG & "/scriptor"
         elsif Home /= "" then Home & "/.local/state/scriptor"
         else "");
   begin
      if Where = "" then
         return "";
      end if;
      if not Ada.Directories.Exists (Where) then
         Ada.Directories.Create_Path (Where);
         Owner_Only (Where, Folder => True);
      end if;
      return Where;
   exception
      when others =>
         return "";
   end State_Folder;

   --  FNV-1a, 64 bits, in hexadecimal: a name for Path's copy.
   function Hash (Path : String) return String is
      H      : Unsigned_64 := 16#CBF2_9CE4_8422_2325#;
      Hex    : constant String := "0123456789abcdef";
      R      : String (1 .. 16);
   begin
      for Ch of Path loop
         H := (H xor Unsigned_64 (Character'Pos (Ch))) * 16#0000_0100_0000_01B3#;
      end loop;
      for K in reverse R'Range loop
         R (K) := Hex (Natural (H and 15) + 1);
         H := Shift_Right (H, 4);
      end loop;
      return R;
   end Hash;

   function Copy_Name (Path : String) return String is
      Folder : constant String := State_Folder;
   begin
      if Folder = "" then
         return "";
      end if;
      if not Ada.Directories.Exists (Folder & "/recovery") then
         Ada.Directories.Create_Path (Folder & "/recovery");
         Owner_Only (Folder & "/recovery", Folder => True);
      end if;
      return Folder & "/recovery/" & Hash (Path) & ".md";
   exception
      when others =>
         return "";
   end Copy_Name;

   --  Name's bytes, or "" (with Ok False) when it cannot be read or is too long.
   function Read_All (Name : String; Ok : out Boolean) return String is
      F : SIO.File_Type;
   begin
      Ok := False;
      if not Ada.Directories.Exists (Name)
        or else Long_Long_Integer (Ada.Directories.Size (Name)) > Largest
      then
         return "";
      end if;
      declare
         S : String (1 .. Natural (Ada.Directories.Size (Name)));
      begin
         SIO.Open (F, SIO.In_File, Name);
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
         Ok := True;
         return S;
      end;
   exception
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Ok := False;
         return "";
   end Read_All;

   --  Bytes written beside Name, then renamed over it, owner only.
   procedure Write_All (Name, Bytes : String; Ok : out Boolean) is
      Temp : constant String := Name & ".writing";
      F    : SIO.File_Type;
   begin
      Ok := False;
      SIO.Create (F, SIO.Out_File, Temp);
      Owner_Only (Temp, Folder => False);
      String'Write (SIO.Stream (F), Bytes);
      SIO.Close (F);
      GNAT.OS_Lib.Rename_File (Temp, Name, Ok);
      if not Ok and then Ada.Directories.Exists (Temp) then
         Ada.Directories.Delete_File (Temp);
      end if;
   exception
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         if Ada.Directories.Exists (Temp) then
            Ada.Directories.Delete_File (Temp);
         end if;
         Ok := False;
   end Write_All;

   procedure Keep (Path, Text : String; Ok : out Boolean) is
      Name : constant String := Copy_Name (Path);
      Size : constant String := Natural'Image (Text'Length);
   begin
      Ok := False;
      if Name = "" or else Path = "" or else (for some Ch of Path => Ch = LF) then
         return;
      end if;
      Write_All (Name, Magic & LF & Path & LF & Size (Size'First + 1 .. Size'Last) & LF & Text, Ok);
   end Keep;

   --  The copy's text, when it is whole and for Path.
   procedure Read_Copy (Path : String; Text : out Unbounded_String; Ok : out Boolean) is
      Name : constant String := Copy_Name (Path);
   begin
      Text := Null_Unbounded_String;
      Ok := False;
      if Name = "" then
         return;
      end if;
      declare
         Read  : Boolean;
         S     : constant String := Read_All (Name, Read);
         Line  : array (1 .. 3) of Natural := [others => 0];   --  where each of the first three lines ends
         Found : Natural := 0;
      begin
         if not Read then
            return;
         end if;
         for K in S'Range loop
            if S (K) = LF then
               Found := Found + 1;
               Line (Found) := K;
               exit when Found = 3;
            end if;
         end loop;
         if Found < 3 or else S (S'First .. Line (1) - 1) /= Magic
           or else S (Line (1) + 1 .. Line (2) - 1) /= Path
           or else Line (3) = Line (2) + 1
           or else (for some Ch of S (Line (2) + 1 .. Line (3) - 1) => Ch not in '0' .. '9')
           or else Line (3) - Line (2) - 1 > 9
           or else Natural'Value (S (Line (2) + 1 .. Line (3) - 1)) /= S'Last - Line (3)
         then
            return;   --  not one of ours, not for Path, or cut short
         end if;
         Text := To_Unbounded_String (S (Line (3) + 1 .. S'Last));
         Ok := True;
      end;
   end Read_Copy;

   function Has (Path : String) return Boolean is
      T  : Unbounded_String;
      Ok : Boolean;
   begin
      Read_Copy (Path, T, Ok);
      return Ok;
   end Has;

   function Kept (Path : String) return String is
      T  : Unbounded_String;
      Ok : Boolean;
   begin
      Read_Copy (Path, T, Ok);
      return To_String (T);
   end Kept;

   procedure Forget (Path : String) is
      Name : constant String := Copy_Name (Path);
   begin
      if Name /= "" and then Ada.Directories.Exists (Name) then
         Ada.Directories.Delete_File (Name);
      end if;
   exception
      when others =>
         null;   --  a copy left over is offered once more, and that is all
   end Forget;

   ------------------------------------------------------------ settings

   function Settings_Name return String is
      Folder : constant String := State_Folder;
   begin
      return (if Folder = "" then "" else Folder & "/settings");
   end Settings_Name;

   function Setting (Name : String) return String is
      File : constant String := Settings_Name;
      Read : Boolean;
   begin
      if File = "" then
         return "";
      end if;
      declare
         S     : constant String := Read_All (File, Read);
         First : Positive := S'First;
      begin
         if not Read then
            return "";
         end if;
         for K in S'Range loop
            if S (K) = LF or else K = S'Last then
               declare
                  L : constant String := S (First .. (if S (K) = LF then K - 1 else K));
               begin
                  if L'Length > Name'Length and then L (L'First .. L'First + Name'Length - 1) = Name
                    and then L (L'First + Name'Length) = '='
                  then
                     return L (L'First + Name'Length + 1 .. L'Last);
                  end if;
               end;
               First := K + 1;
            end if;
         end loop;
         return "";
      end;
   end Setting;

   procedure Set_Setting (Name, Value : String) is
      File : constant String := Settings_Name;
      Read : Boolean;
      Out_S : Unbounded_String;
      Ok   : Boolean;
   begin
      if File = "" or else Name = ""
        or else (for some Ch of Name => Ch = '=' or else Ch = LF)
        or else (for some Ch of Value => Ch = LF)
      then
         return;
      end if;
      declare
         S     : constant String := Read_All (File, Read);
         First : Positive := S'First;
      begin
         for K in S'Range loop
            if S (K) = LF or else K = S'Last then
               declare
                  L : constant String := S (First .. (if S (K) = LF then K - 1 else K));
               begin
                  if L /= "" and then not (L'Length > Name'Length
                                           and then L (L'First .. L'First + Name'Length - 1) = Name
                                           and then L (L'First + Name'Length) = '=')
                  then
                     Append (Out_S, L & LF);
                  end if;
               end;
               First := K + 1;
            end if;
         end loop;
      end;
      Append (Out_S, Name & "=" & Value & LF);
      Write_All (File, To_String (Out_S), Ok);
   end Set_Setting;

end Scriptor.Recovery;
