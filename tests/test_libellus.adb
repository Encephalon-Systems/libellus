--  Libellus's tests: the character-level packages, then the spec's examples
--  (tests/spec/cases.dat). Run from the crate's folder. Exit status 1 on any
--  failure.
with Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO; use Ada.Text_IO;
with Libellus;          use Libellus;
with Libellus.Classes;  use Libellus.Classes;
with Libellus.Blocks;
with Libellus.Entities;
with Libellus.HTML;
with Libellus.Inlines;
with Libellus.HTML.Conformance;
with Libellus.Markup;
with Libellus.UTF8;

procedure Test_Libellus is

   Failures : Natural := 0;

   procedure Expect (Ok : Boolean; What : String) is
   begin
      if Ok then
         Put_Line ("ok   " & What);
      else
         Put_Line ("FAIL " & What);
         Failures := Failures + 1;
      end if;
   end Expect;

   function Bytes (Codes : String) return String is (Codes);

   ------------------------------------------------------------------ UTF-8

   procedure Decodes (S : String; C : Code_Point; Length : Positive; What : String) is
      Got : Code_Point;
      Len : Positive;
   begin
      UTF8.Decode (S, S'First, Got, Len);
      Expect (Got = C and then Len = Length, "UTF-8: " & What);
   end Decodes;

   type Limits is array (1 .. 8) of Code_Point;

   procedure Test_UTF8 is
      Buf : String (1 .. 4) := [others => ' '];
      Ok  : Boolean := True;
   begin
      Decodes ("a", 97, 1, "ASCII");
      Decodes (Bytes ([Character'Val (16#C3#), Character'Val (16#A9#)]), 16#E9#, 2, "two bytes");
      Decodes (Bytes ([Character'Val (16#E2#), Character'Val (16#82#), Character'Val (16#AC#)]), 16#20AC#, 3,
               "three bytes");
      Decodes (Bytes ([Character'Val (16#F0#), Character'Val (16#9F#), Character'Val (16#98#),
                       Character'Val (16#80#)]), 16#1F600#, 4, "four bytes");
      Decodes (Bytes ([Character'Val (16#80#)]), Replacement, 1, "a stray continuation byte");
      Decodes (Bytes ([Character'Val (16#C0#), Character'Val (16#AF#)]), Replacement, 1, "an overlong form");
      Decodes (Bytes ([Character'Val (16#ED#), Character'Val (16#A0#), Character'Val (16#80#)]), Replacement, 1,
               "a surrogate");
      Decodes (Bytes ([Character'Val (16#E2#), Character'Val (16#82#)]), Replacement, 1, "a truncated sequence");
      Decodes (Bytes ([Character'Val (16#F4#), Character'Val (16#90#), Character'Val (16#80#),
                       Character'Val (16#80#)]), Replacement, 1, "past U+10FFFF");
      for C of Limits'(0, 16#7F#, 16#80#, 16#7FF#, 16#800#, 16#FFFF#, 16#10000#, 16#10FFFF#) loop
         declare
            Got : Code_Point;
            Len : Positive;
         begin
            UTF8.Encode (C, Buf, 1);
            UTF8.Decode (Buf (1 .. UTF8.Encoded_Length (C)), 1, Got, Len);
            Ok := Ok and then Got = C and then Len = UTF8.Encoded_Length (C);
         end;
      end loop;
      Expect (Ok, "UTF-8: encoding and decoding agree at every length's limits");
      declare
         S : constant String := "a" & [Character'Val (16#E2#), Character'Val (16#82#), Character'Val (16#AC#)] & "b";
      begin
         Expect (UTF8.Previous_Start (S, 5) = 2 and then UTF8.Previous_Start (S, 2) = 1
                 and then UTF8.Previous_Start (S, 6) = 5,
                 "UTF-8: the code point before a position");
         Expect (UTF8.Previous_Start (S (2 .. 3), 4) = 3, "UTF-8: a cut sequence steps back one byte");
      end;
   end Test_UTF8;

   ---------------------------------------------------------------- classes

   procedure Test_Classes is
   begin
      Expect ((for all Ch of String'("!""#$%&'()*+,-./:;<=>?@[\]^_`{|}~") => Is_ASCII_Punctuation (Ch))
              and then not Is_ASCII_Punctuation ('a') and then not Is_ASCII_Punctuation (' '),
              "classes: ASCII punctuation");
      --  The section sign (Po), the euro sign (Sc), the ideographic comma.
      Expect (Is_Unicode_Punctuation (Character'Pos ('!')) and then Is_Unicode_Punctuation (16#A7#)
              and then Is_Unicode_Punctuation (16#20AC#)
              and then Is_Unicode_Punctuation (16#3001#)
              and then not Is_Unicode_Punctuation (Character'Pos ('a'))
              and then not Is_Unicode_Punctuation (16#E9#)
              and then not Is_Unicode_Punctuation (16#10FFFF#),
              "classes: Unicode punctuation (P and S)");
      Expect (Is_Unicode_Whitespace (9) and then Is_Unicode_Whitespace (32) and then Is_Unicode_Whitespace (16#A0#)
              and then Is_Unicode_Whitespace (16#3000#) and then not Is_Unicode_Whitespace (11)
              and then not Is_Unicode_Whitespace (16#200B#),
              "classes: Unicode whitespace (Zs, tab, LF, FF, CR)");
   end Test_Classes;

   --------------------------------------------------------------- entities

   procedure Test_Entities is
      One, Two : Code_Point;
      Found    : Boolean;
   begin
      Entities.Lookup ("amp", One, Two, Found);
      Expect (Found and then One = 38 and then Two = 0, "entities: amp");
      Entities.Lookup ("ngE", One, Two, Found);
      Expect (Found and then One = 16#2267# and then Two = 16#338#, "entities: ngE, two code points");
      Entities.Lookup ("AElig", One, Two, Found);
      Expect (Found and then One = 16#C6#, "entities: AElig, the first in order");
      Entities.Lookup ("zwnj", One, Two, Found);
      Expect (Found and then One = 16#200C#, "entities: zwnj, the last in order");
      Entities.Lookup ("ThisIsNotDefined", One, Two, Found);
      Expect (not Found, "entities: an unknown name");
      Entities.Lookup ("AMP", One, Two, Found);
      Expect (Found and then One = 38, "entities: names are case-sensitive (AMP is one of its own)");
      Entities.Lookup ("", One, Two, Found);
      Expect (not Found, "entities: the empty name");
   end Test_Entities;

   ------------------------------------------------------------ spec cases

   function Read (Path : String) return String is
      package SIO renames Ada.Streams.Stream_IO;
      F : SIO.File_Type;
      N : constant Natural := Natural (Ada.Directories.Size (Path));
   begin
      return S : String (1 .. N) do
         SIO.Open (F, SIO.In_File, Path);
         String'Read (SIO.Stream (F), S);
         SIO.Close (F);
      end return;
   end Read;

   --  Markdown as the spec's HTML (raw HTML passed through, as the spec has it).
   function As_Spec (Markdown : String) return String is
      D : Blocks.Document (Max_Nodes => Blocks.Node_Id (2 * Markdown'Length + 2),
                           Max_Lines => Blocks.Line_Id (Markdown'Length + 1));
      B : HTML.Buffer (Capacity => 16 * Markdown'Length + 256);
      C : Inlines.Content (Inlines.Text_Room (Markdown), Inlines.Inline_Room (Markdown), D.Max_Nodes,
                           Inlines.Reference_Room (Markdown), Inlines.Label_Room (Markdown),
                           Inlines.Stack_Room (Markdown));
   begin
      Blocks.Parse (Markdown, D);
      Inlines.Read (Markdown, D, C);
      HTML.Conformance.Render_As_Spec (Markdown, D, C, B);
      return HTML.Output (B);
   end As_Spec;

   --  The same through the library's own, safe, renderer.
   function Safely (Markdown : String) return String is
      D : Blocks.Document (Max_Nodes => Blocks.Node_Id (2 * Markdown'Length + 2),
                           Max_Lines => Blocks.Line_Id (Markdown'Length + 1));
      B : HTML.Buffer (Capacity => 16 * Markdown'Length + 256);
      C : Inlines.Content (Inlines.Text_Room (Markdown), Inlines.Inline_Room (Markdown), D.Max_Nodes,
                           Inlines.Reference_Room (Markdown), Inlines.Label_Room (Markdown),
                           Inlines.Stack_Room (Markdown));
   begin
      Blocks.Parse (Markdown, D);
      Inlines.Read (Markdown, D, C);
      HTML.Render (Markdown, D, C, B);
      return HTML.Output (B);
   end Safely;

   type Section_Count is record
      Name         : String (1 .. 40) := [others => ' '];
      Name_Last    : Natural := 0;
      Passed, Seen : Natural := 0;
   end record;
   Sections : array (1 .. 40) of Section_Count;
   Section_Total : Natural := 0;

   procedure Count_Case (Section : String; Ok : Boolean) is
      S : Natural := 0;
   begin
      for K in 1 .. Section_Total loop
         if Sections (K).Name (1 .. Sections (K).Name_Last) = Section then
            S := K;
         end if;
      end loop;
      if S = 0 then
         Section_Total := Section_Total + 1;
         S := Section_Total;
         Sections (S).Name_Last := Natural'Min (40, Section'Length);
         Sections (S).Name (1 .. Sections (S).Name_Last) :=
           Section (Section'First .. Section'First + Sections (S).Name_Last - 1);
      end if;
      Sections (S).Seen := Sections (S).Seen + 1;
      if Ok then
         Sections (S).Passed := Sections (S).Passed + 1;
      end if;
   end Count_Case;

   --  The cases in File (the form of tests/spec/cases.dat): there must be
   --  Expected of them, numbered in order.
   procedure Test_Cases (File : String; Expected : Positive; What : String) is
      Data   : constant String := Read (File);
      I      : Positive := Data'First;
      Count  : Natural := 0;
      Passed : Natural := 0;
      Show   : constant Boolean := Ada.Command_Line.Argument_Count > 0;

      --  The next field, up to Stop, from I; I moves past Stop.
      function Field (Stop : Character) return String is
         J : Positive := I;
      begin
         while Data (J) /= Stop loop
            J := J + 1;
         end loop;
         return R : constant String := Data (I .. J - 1) do
            I := J + 1;
         end return;
      end Field;
   begin
      while I <= Data'Last loop
         declare
            Example  : constant Positive := Positive'Value (Field (ASCII.HT));
            Section  : constant String := Field (ASCII.HT);
            MD_Bytes : constant Natural := Natural'Value (Field (ASCII.HT));
            HT_Bytes : constant Natural := Natural'Value (Field (ASCII.LF));
            Markdown : constant String := Data (I .. I + MD_Bytes - 1);
            HTML     : constant String := Data (I + MD_Bytes .. I + MD_Bytes + HT_Bytes - 1);
            Got      : constant String := As_Spec (Markdown);
         begin
            I := I + MD_Bytes + HT_Bytes + 1;
            Count := Count + 1;
            Count_Case (Section, Got = HTML);
            if Got = HTML then
               Passed := Passed + 1;
            elsif Show and then (Ada.Command_Line.Argument (1) = Section
                                 or else Ada.Command_Line.Argument (1) = Example'Image (2 .. Example'Image'Last))
            then
               Put_Line ("---- example" & Example'Image & " (" & Section & ")");
               Put_Line (Markdown & "---- expected");
               Put_Line (HTML & "---- got");
               Put_Line (Got);
            end if;
            if Example /= Count then
               Expect (False, What & ": example" & Example'Image & " out of order");
            end if;
         end;
      end loop;
      Expect (Count = Expected, What & ": all" & Expected'Image & " cases read");
      Expect (Passed = Count, What & ": every case as expected");
      for K in 1 .. Section_Total loop
         Put_Line ("     " & Sections (K).Name (1 .. Sections (K).Name_Last) & ":" & Sections (K).Passed'Image
                   & " of" & Sections (K).Seen'Image);
      end loop;
      Section_Total := 0;
      Sections := [others => <>];
      Put_Line (What & " passed:" & Passed'Image & " of" & Count'Image);
   end Test_Cases;

   procedure Test_Safety is
   begin
      Expect (Safely ("<script>alert(1)</script>" & ASCII.LF) = "&lt;script&gt;alert(1)&lt;/script&gt;" & ASCII.LF,
              "safety: an HTML block is written as text");
      Expect (As_Spec ("<div>x</div>" & ASCII.LF) = "<div>x</div>" & ASCII.LF,
              "safety: the conformance renderer alone passes it through");
      Expect (Safely ("[a](javascript:alert(1))" & ASCII.LF) = "<p><a href="""">a</a></p>" & ASCII.LF,
              "safety: a javascript: link goes nowhere");
      Expect (Safely ("[a](JaVaScRiPt&#58;alert(1))" & ASCII.LF) = "<p><a href="""">a</a></p>" & ASCII.LF,
              "safety: so does one hidden by case and a character reference");
      Expect (Safely ("[a](vbscript:x) [b](file:///etc/passwd)" & ASCII.LF)
              = "<p><a href="""">a</a> <a href="""">b</a></p>" & ASCII.LF,
              "safety: vbscript: and file: links go nowhere");
      Expect (Safely ("![a](data:text/html,x) ![b](data:image/png;base64,AA)" & ASCII.LF)
              = "<p><img src="""" alt=""a"" /> <img src=""data:image/png;base64,AA"" alt=""b"" /></p>" & ASCII.LF,
              "safety: data: only for pictures");
      Expect (Safely ("a <b onclick=""x"">b</b>" & ASCII.LF)
              = "<p>a &lt;b onclick=&quot;x&quot;&gt;b&lt;/b&gt;</p>" & ASCII.LF,
              "safety: inline HTML is written as text");
      Expect (Safely ("![<img src=x>](/p.png)" & ASCII.LF) = "<p><img src=""/p.png"" alt=""&lt;img src=x&gt;"" /></p>"
              & ASCII.LF, "safety: HTML in an image's description stays text");
      Expect (Safely ("9999999999. x" & ASCII.LF) = "<p>9999999999. x</p>" & ASCII.LF,
              "safety: a ten-digit list number is text, not an overflow");
      Expect (Safely ("x <!-- a <? b --> c <!-- d <?" & ASCII.LF)
              = "<p>x &lt;!-- a &lt;? b --&gt; c &lt;!-- d &lt;?</p>" & ASCII.LF,
              "safety: raw HTML that never ends is text, after some that does");
      declare
         Nothing : constant String (0 .. -1) := [others => ' '];
      begin
         Expect (Safely (Nothing) = "", "safety: an empty text may have any bounds");
      end;
   end Test_Safety;

   --  tests/commonmark_test.md, a document using all of CommonMark, read
   --  both ways. Its spec HTML is from markdown-it-py 4.0.0 (a reference
   --  implementation) with no link refused; Libellus differs only where its
   --  safety rule sends a javascript: link nowhere.
   procedure Test_Document is
      Source  : constant String := Read ("tests/commonmark_test.md");
      Spec    : constant String := Read ("tests/commonmark_test.html");
      Safe    : constant String := Read ("tests/commonmark_test.safe.html");
      Unsafe  : constant String := "href=""javascript:alert(1)""";
      Nowhere : constant String := "href=""""";
      Got     : constant String := As_Spec (Source);
      At_Link : Natural := 0;
   begin
      for I in Spec'First .. Spec'Last - Unsafe'Length + 1 loop
         if Spec (I .. I + Unsafe'Length - 1) = Unsafe then
            At_Link := I;
         end if;
      end loop;
      Expect (At_Link > 0
              and then Got = Spec (Spec'First .. At_Link - 1) & Nowhere
                             & Spec (At_Link + Unsafe'Length .. Spec'Last),
              "document: commonmark_test.md as the spec has it");
      Expect (Safely (Source) = Safe, "document: commonmark_test.md, safely");
   end Test_Document;

   --  Every pipe table case damaged at random, many times over (a byte
   --  changed to one of the bytes tables are made of, or to any byte, or
   --  cut): read and rendered without an exception, both ways.
   procedure Test_Damaged_Tables is
      Data    : constant String := Read ("tests/spec/tables.dat");
      I       : Positive := Data'First;
      type Bits is mod 2**64;
      Seed    : Bits := 20_261_230;
      Count   : Natural := 0;
      Picks   : constant String := "|-:\` *[]()" & ASCII.LF & ASCII.HT & "a<>!_";

      function Next (Below : Positive) return Natural is
      begin
         Seed := Seed * 6_364_136_223_846_793_005 + 1_442_695_040_888_963_407;
         return Natural ((Seed / 2**33) mod Bits (Below));
      end Next;

      function Field (Stop : Character) return String is
         J : Positive := I;
      begin
         while Data (J) /= Stop loop
            J := J + 1;
         end loop;
         return R : constant String := Data (I .. J - 1) do
            I := J + 1;
         end return;
      end Field;
   begin
      while I <= Data'Last loop
         declare
            Unused_Example : constant String := Field (ASCII.HT);
            Unused_Section : constant String := Field (ASCII.HT);
            MD_Bytes : constant Natural := Natural'Value (Field (ASCII.HT));
            HT_Bytes : constant Natural := Natural'Value (Field (ASCII.LF));
            Markdown : constant String := Data (I .. I + MD_Bytes - 1);
         begin
            I := I + MD_Bytes + HT_Bytes + 1;
            for Round in 1 .. 12 loop
               declare
                  M : String := Markdown;
                  Cut : Natural := M'Last;
               begin
                  for Change in 1 .. 1 + Next (4) loop
                     declare
                        At_K : constant Positive := M'First + Next (M'Length);
                     begin
                        case Next (3) is
                           when 0 => M (At_K) := Picks (Picks'First + Next (Picks'Length));
                           when 1 => M (At_K) := Character'Val (Next (256));
                           when others => Cut := Natural'Min (Cut, At_K);
                        end case;
                     end;
                  end loop;
                  declare
                     Unused_Spec : constant String := As_Spec (M (M'First .. Cut));
                     Unused_Safe : constant String := Safely (M (M'First .. Cut));
                  begin
                     Count := Count + 1;
                  end;
               end;
            end loop;
         end;
      end loop;
      Expect (Count > 15_000, "damaged pipe tables: " & Count'Image & " read without an exception");
   end Test_Damaged_Tables;

   --  The tags a document uses for what Markdown has no syntax for, and
   --  tables made of them: what is read, and what is left as text.
   procedure Test_Markup is
      use Libellus.Markup;

      function Name (S : String) return Tag_Name is
         T : Tag;
      begin
         Read_Tag (S, S'First, S'Last, T);
         return (if T.Name /= None and then T.Last = S'Last then T.Name else None);
      end Name;

      function Checked (S : String) return Boolean is
         T : Tag;
      begin
         Read_Tag (S, S'First, S'Last, T);
         return T.Name = Checkbox and then T.Checked;
      end Checked;

      function Href (S : String) return String is
         T : Tag;
      begin
         Read_Tag (S, S'First, S'Last, T);
         return (if T.Name = Anchor then S (T.Href_First .. T.Href_Last) else "?");
      end Href;

      function Cells_Of (S : String) return Integer is
         Cells : Cell_Array (1 .. 16);
         Count : Natural;
         Ok    : Boolean;
      begin
         Read_Table (S, S'First, S'Last, Cells, Count, Ok);
         return (if Ok then Count else -1);
      end Cells_Of;

      LF : constant String := [ASCII.LF];
      Good : constant String :=
        "<table>" & LF & "<thead>" & LF & "<tr><th>A</th><th>B</th></tr>" & LF & "</thead>" & LF
        & "<tbody>" & LF & "<tr><td><em>x</em> &amp; y</td><td></td></tr>" & LF & "</tbody>" & LF & "</table>";
   begin
      Expect (Name ("<em>") = Emphasis and then Name ("</EM>") = Emphasis and then Name ("<b>") = Strong
              and then Name ("<del>") = Deleted and then Name ("</s >") = Struck and then Name ("<br>") = Break
              and then Name ("<br/>") = Break and then Name ("<br />") = Break and then Name ("<sup>") = Superscript,
              "markup: the inline tags");
      Expect (Name ("<em class=""x"">") = None and then Name ("<span>") = None and then Name ("<script>") = None
              and then Name ("</br>") = None and then Name ("<em/>") = None and then Name ("<em") = None
              and then Name ("<td style=""x"">") = None,
              "markup: other tags, and these with attributes, are not read");
      Expect (Href ("<a href=""https://x.org/"">") = "https://x.org/" and then Href ("<a href='y'>") = "y"
              and then Href ("<a href=z>") = "z" and then Name ("<a>") = None
              and then Name ("<a href=""x"" onclick=""y"">") = None and then Name ("<a hrefx=""x"">") = None
              and then Name ("<a href=""x""href=""y"">") = None,
              "markup: an anchor has an href and nothing else");
      Expect (Name ("<input type=""checkbox"" disabled>") = Checkbox
              and then Checked ("<input type=""checkbox"" checked disabled>")
              and then Checked ("<input checked type=checkbox>")
              and then not Checked ("<input type=""checkbox"">")
              and then Name ("<input type=""text"">") = None and then Name ("<input>") = None
              and then Name ("<input type=""checkbox"" name=""x"">") = None and then Name ("</input>") = None,
              "markup: a checkbox, checked or not, and nothing else");
      Expect (Name ("<audio src=""river.flac"" controls>") = Audio and then Name ("</audio>") = Audio
              and then Name ("<video controls loop muted autoplay preload=""none"">") = Video
              and then Name ("<video src=v.webm poster=""p.png"" width=""640"" height=""360"" title=""T"">") = Video
              and then Name ("<source src=""a.ogg"" type=""audio/ogg"">") = Media_Source
              and then Name ("<source src=""a.ogg"" />") = Media_Source,
              "markup: audio, video and their sources");
      declare
         T : Tag;
         S : constant String := "<video src=""clip.webm"" controls>";
      begin
         Read_Tag (S, S'First, S'Last, T);
         Expect (T.Name = Video and then S (T.Href_First .. T.Href_Last) = "clip.webm",
                 "markup: a media tag's address is kept");
      end;
      Expect (Name ("<audio onplay=""x"">") = None and then Name ("<audio poster=""p.png"">") = None
              and then Name ("<source type=""audio/ogg"">") = None and then Name ("</source>") = None
              and then Name ("<video src=""a"" src=""b"">") = None and then Name ("<audio/>") = None
              and then Name ("<track src=""t.vtt"">") = None and then Name ("<audio preload>") = None,
              "markup: media tags with anything else stay text");
      Expect (Cells_Of (Good) = 4, "markup: a table, with head and body");
      Expect (Cells_Of ("<table><tr><td>1</td></tr></table>") = 1
              and then Cells_Of ("  <table><tr><td>a < b</td></tr></table>  ") = 1,
              "markup: the smallest table, and a lone '<' in a cell");
      Expect (Cells_Of ("<table></table>") = -1
              and then Cells_Of ("<table><tr><td>1</td></tr>") = -1
              and then Cells_Of ("<table><tr><td>1</tr></table>") = -1
              and then Cells_Of ("<table><tr><td>1</td></tr></table><p>") = -1
              and then Cells_Of ("<table><tr><td><table></table></td></tr></table>") = -1
              and then Cells_Of ("<table><td>1</td></table>") = -1
              and then Cells_Of ("<table class=""x""><tr><td>1</td></tr></table>") = -1
              and then Cells_Of ("<div><table><tr><td>1</td></tr></table></div>") = -1,
              "markup: what is not a table and nothing else stays text");
      declare
         Three : constant String := "<table><tr><th>H</th><td>x</td></tr><tr><td>y</td></tr></table>";
         Cells : Cell_Array (1 .. 3);
         Count : Natural;
         Ok    : Boolean;
      begin
         Read_Table (Good, Good'First, Good'Last, Cells, Count, Ok);
         Expect (not Ok, "markup: a table with more cells than room is not read");
         Read_Table (Three, Three'First, Three'Last, Cells, Count, Ok);
         Expect (Ok and then Count = 3 and then Cells (1).Header and then not Cells (2).Header
                 and then Cells (2).Column = 2 and then Cells (3).Row = 2 and then Cells (3).Column = 1,
                 "markup: each cell's row, column and kind");
      end;
   end Test_Markup;

begin
   Test_UTF8;
   Test_Markup;
   Test_Classes;
   Test_Entities;
   Test_Safety;
   Test_Cases ("tests/spec/cases.dat", 652, "CommonMark 0.31.2 spec examples");
   --  Pipe tables: GFM's 8 examples, and cases checked against cmark-gfm.
   Test_Cases ("tests/spec/tables.dat", 1580, "pipe table cases");
   Test_Damaged_Tables;
   --  GFM's strikethrough and task lists: their examples, and cases checked against cmark-gfm.
   Test_Cases ("tests/spec/gfm.dat", 8169, "GFM cases");
   --  A document is read on the stack (As_Spec, Safely), and the contracts
   --  make those frames larger: past the usual 8 MB for this one.
   declare
      task Document_Task with Storage_Size => 64 * 2**20;
      task body Document_Task is
      begin
         Test_Document;
      end Document_Task;
   begin
      null;   --  waits for the task
   end;
   New_Line;
   if Failures = 0 then
      Put_Line ("all passed");
   else
      Put_Line (Natural'Image (Failures) & " failed");
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Test_Libellus;
