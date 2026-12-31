--  Random edits, each checked as it is made: the editor's buffer driven
--  as the window drives it (on the page and in the Markdown), and after
--  every step
--    * nothing is raised, contracts included (-gnata);
--    * the cursor and the selection's ends are in the text and between
--      characters, and the text is UTF-8;
--    * Libellus reads the text, and Lector lays it out and finds the
--      cursor, the characters beside it and a point on the page;
--    * Undo then Redo gives back the same text.
--  At an episode's end every step is undone, which must give back the
--  text it began with, unmodified, and every step redone, the text it
--  ended with. A failure prints the seed, the episode and its steps.
with Ada.Command_Line;          use Ada.Command_Line;
with Ada.Exceptions;
with Ada.Numerics.Discrete_Random;
with Ada.Strings.Unbounded;     use Ada.Strings.Unbounded;
with Ada.Text_IO;               use Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Libellus.Blocks;          use type Libellus.Blocks.Status;
with Libellus.Inlines;
with Lector.Pages;              use Lector.Pages;
with Scriptor.Buffers;          use Scriptor.Buffers;

procedure Test_Random_Edits is
   LF : constant Character := ASCII.LF;
   HT : constant Character := ASCII.HT;

   package Dice is new Ada.Numerics.Discrete_Random (Natural);
   G : Dice.Generator;
   function Roll (N : Positive) return Natural is (Dice.Random (G) mod N);

   Seed     : constant Integer := (if Argument_Count >= 1 then Integer'Value (Argument (1)) else 1);
   Episodes : constant Positive := (if Argument_Count >= 2 then Positive'Value (Argument (2)) else 200);
   Steps    : constant := 120;

   Starts : constant array (1 .. 10) of Unbounded_String :=
     [To_Unbounded_String (""),
      To_Unbounded_String ("# Title" & LF & LF & "Some *words* and **more**." & LF),
      To_Unbounded_String ("- one" & LF & "- two" & LF & "  - nested" & LF & "    1. deep" & LF & "- three"),
      To_Unbounded_String ("- a" & LF & HT & "- tabbed" & LF & HT & HT & "- twice" & LF & HT & "  text of it"),
      To_Unbounded_String ("> quoted" & LF & "> more" & LF & LF & "```" & LF & HT & "code" & LF & "```" & LF),
      To_Unbounded_String ("A <mark>lit</mark>, <u>under</u> and <s>gone</s> <span>x</span>." & LF),
      To_Unbounded_String ("Crlf line" & ASCII.CR & LF & "next" & ASCII.CR & LF),
      To_Unbounded_String ("Accents é, dashes — and ✓ marks; [a link](x.md) ![p](y.png) &amp; `code`"),
      To_Unbounded_String ("1. one" & LF & "2. two" & LF & LF & "    indented code" & LF & LF & "***" & LF),
      To_Unbounded_String ("***both*** **bold *and* italic** \* not" & LF & "Setext" & LF & "===" & LF)];

   Pieces : constant array (1 .. 24) of Unbounded_String :=
     [To_Unbounded_String ("a"), To_Unbounded_String ("word "), To_Unbounded_String (" "),
      To_Unbounded_String ("" & LF), To_Unbounded_String ("" & HT), To_Unbounded_String ("*"),
      To_Unbounded_String ("**"), To_Unbounded_String ("_"), To_Unbounded_String ("`"),
      To_Unbounded_String ("- "), To_Unbounded_String ("1. "), To_Unbounded_String ("> "),
      To_Unbounded_String ("# "), To_Unbounded_String ("```"), To_Unbounded_String ("<mark>"),
      To_Unbounded_String ("</u>"), To_Unbounded_String ("["), To_Unbounded_String ("]("),
      To_Unbounded_String ("é"), To_Unbounded_String ("—"), To_Unbounded_String ("&amp;"),
      To_Unbounded_String ("\"), To_Unbounded_String ("    "), To_Unbounded_String ("" & ASCII.CR & LF)];

   type Doc_Access is access Libellus.Blocks.Document;
   type Text_Access is access Libellus.Inlines.Content;
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Blocks.Document, Doc_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Libellus.Inlines.Content, Text_Access);

   B       : Buffer;
   P       : Lector.Pages.Page;
   D       : Doc_Access;
   Text_Of : Text_Access;
   Log     : Unbounded_String;   --  the episode's steps
   Done    : Natural := 0;
   Failed  : exception;

   procedure Fail (Why : String) is
   begin
      Put_Line ("FAIL: " & Why);
      Put_Line ("steps:" & To_String (Log));
      Put_Line ("text: [" & Text (B) & "] cursor" & Cursor (B)'Image & " anchor" & Anchor (B)'Image);
      raise Failed;
   end Fail;

   function Continuation (C : Character) return Boolean is (Character'Pos (C) in 16#80# .. 16#BF#);

   function Valid_UTF8 (S : String) return Boolean is
      I : Positive := S'First;
   begin
      while I <= S'Last loop
         declare
            C : constant Natural := Character'Pos (S (I));
            N : constant Natural :=
              (if C < 16#80# then 0 elsif C in 16#C2# .. 16#DF# then 1
               elsif C in 16#E0# .. 16#EF# then 2 elsif C in 16#F0# .. 16#F4# then 3 else 9);
         begin
            if N = 9 or else I + N > S'Last then
               return False;
            end if;
            for K in 1 .. N loop
               if not Continuation (S (I + K)) then
                  return False;
               end if;
            end loop;
            I := I + N + 1;
         end;
      end loop;
      return True;
   end Valid_UTF8;

   function Between (S : String; Position : Natural) return Boolean
   is (Position <= S'Length and then (Position = S'Length or else not Continuation (S (S'First + Position))));

   --  Read and lay out the text as the window does.
   procedure Read_And_Lay_Out is
      S : constant String := Text (B);
   begin
      Free (D);
      Free (Text_Of);
      D := new Libellus.Blocks.Document
        (Max_Nodes => Libellus.Blocks.Node_Id (2 * S'Length + 2), Max_Lines => Libellus.Blocks.Line_Id (S'Length + 1));
      Text_Of := new Libellus.Inlines.Content
        (Libellus.Inlines.Text_Room (S), Libellus.Inlines.Inline_Room (S), D.Max_Nodes,
         Libellus.Inlines.Reference_Room (S), Libellus.Inlines.Label_Room (S),
         Libellus.Inlines.Stack_Room (S));
      Libellus.Blocks.Parse (S, D.all);
      if D.Result /= Libellus.Blocks.Parsed then
         Fail ("not read: " & D.Result'Image);
      end if;
      Libellus.Inlines.Read (S, D.all, Text_Of.all);
      Forget_Layout (P);
      Lay_Out (P, S, D.all, Text_Of.all, 300 + Roll (500));
   end Read_And_Lay_Out;

   procedure Note (What : String) is
   begin
      Append (Log, " " & What);
   end Note;

   --  One step, as a key or a button does it.
   procedure Step is
      First, Last : Natural;
      Found       : Boolean;
      X, Y        : Integer;
      H           : Natural;
   begin
      case Roll (44) is
         when 0 .. 9 =>
            declare
               Piece : constant String := To_String (Pieces (Pieces'First + Roll (Pieces'Length)));
            begin
               Note ("type:" & (if Piece = "" & LF then "LF" elsif Piece = "" & HT then "TAB" else Piece));
               Insert (B, Piece);
            end;
         when 10 =>
            Note ("left"); Left (B, Extend => Roll (3) = 0);
         when 11 =>
            Note ("right"); Right (B, Extend => Roll (3) = 0);
         when 12 =>
            Note ("up"); Up (B, Extend => Roll (3) = 0);
         when 13 =>
            Note ("down"); Down (B, Extend => Roll (3) = 0);
         when 14 =>
            Note ("home"); Line_Start (B, Extend => Roll (3) = 0);
         when 15 =>
            Note ("end"); Line_End (B, Extend => Roll (3) = 0);
         when 16 =>
            declare
               To : constant Natural := Roll (Length (B) + 1);
            begin
               Note ("place" & To'Image);
               Place (B, To, Extend => Roll (3) = 0);
            end;
         when 17 =>
            Note ("backspace"); Backspace (B);
         when 18 =>
            Note ("delete"); Delete (B);
         when 19 =>   --  Backspace on the page
            Note ("page-backspace");
            if Has_Selection (B) then
               Backspace (B);
            elsif At_Block_Start (B) then
               Join_Back (B);
            else
               Char_Before (P, Cursor (B), First, Last, Found);
               if Found then
                  Remove (B, First - 1, Last);
               else
                  Backspace (B);
               end if;
            end if;
         when 20 =>   --  Delete on the page
            Note ("page-delete");
            if Has_Selection (B) then
               Delete (B);
            elsif At_Line_End (B) then
               Join_Forward (B);
            else
               Char_After (P, Cursor (B), First, Last, Found);
               if Found then
                  Remove (B, First - 1, Last);
                  Place (B, First - 1);
               else
                  Delete (B);
               end if;
            end if;
         when 21 =>
            Note ("page-enter"); Page_Enter (B);
         when 22 =>
            declare
               L : constant Heading_Level := Heading_Level (Roll (7));
            begin
               Note ("heading" & L'Image); Set_Heading (B, L);
            end;
         when 23 =>
            Note ("bullets"); Make_List (B, Bullets);
         when 24 =>
            Note ("numbers"); Make_List (B, Numbers);
         when 25 =>
            Note ("no-list"); Remove_List (B);
         when 26 =>
            Note ("indent"); Indent_Item (B);
         when 27 =>
            Note ("outdent"); Outdent_Item (B);
         when 28 =>
            Note ("quote"); Toggle_Quote (B);
         when 29 =>
            Note ("code-block"); Toggle_Code_Block (B);
         when 30 =>
            declare
               K : constant Inline_Kind := Inline_Kind'Val (Roll (Inline_Kind'Pos (Inline_Kind'Last) + 1));
            begin
               Note ("inline:" & K'Image); Toggle_Inline (B, K);
            end;
         when 31 =>
            declare
               K : constant Tag_Kind := Tag_Kind'Val (Roll (3));
            begin
               Note ("tag:" & K'Image); Toggle_Tag (B, K);
            end;
         when 32 =>
            Note ("link"); Insert_Link (B, (if Roll (2) = 0 then "a b.md" else "x.md"));
         when 33 =>
            Note ("picture"); Insert_Picture (B, "p.png");
         when 34 =>
            Note ("rule"); Insert_Rule (B);
         when 35 =>
            Note ("undo");
            if Can_Undo (B) then
               Undo (B);
            end if;
         when 36 =>
            Note ("redo");
            if Can_Redo (B) then
               Redo (B);
            end if;
         when 37 =>
            Note ("cut"); Cut (B);
         when 38 =>   --  a click on the page
            Read_And_Lay_Out;
            Position_At (P, Roll (800), Roll (Natural'Max (1, Height (P) + 40)), First, Found);
            Note ("click");
            if Found then
               if First > Length (B) then
                  Fail ("a click outside the text");
               end if;
               Place (B, First);
            end if;
         when 39 .. 42 =>   --  find and replace
            declare
               S    : constant String := Text (B);
               From : constant Natural := Roll (S'Length + 1);
               Long : constant Natural := Natural'Min (S'Length - From, 1 + Roll (4));
               --  A piece of the text itself (it may start or end inside a
               --  character), or a word that may not be there.
               Pattern : constant String :=
                 (if Roll (3) > 0 and then Long > 0 then S (S'First + From .. S'First + From + Long - 1)
                  else (case Roll (4) is when 0 => "a", when 1 => "*", when 2 => "caf" & Character'Val (16#C3#)
                        & Character'Val (16#A9#), when others => ""));
               By : constant String :=
                 (case Roll (5) is when 0 => "", when 1 => "x", when 2 => "- ", when 3 => "a" & LF & "b",
                  when others => "**" & Character'Val (16#C3#) & Character'Val (16#A9#) & "**");
               N  : Natural;
               Ok : Boolean;
            begin
               case Roll (4) is
                  when 0 =>
                     Note ("find"); Find_Next (B, Pattern, Backward => Roll (2) = 0, Found => Ok);
                  when 1 =>
                     Note ("find-from"); Find (B, Pattern, Roll (S'Length + 1), Roll (2) = 0, Ok);
                     if Ok and then Match_Number (B, Pattern) not in 1 .. Count_Matches (B, Pattern) then
                        Fail ("a match found but not counted");
                     end if;
                  when 2 =>
                     Note ("replace"); Replace_Found (B, Pattern, By, Ok);
                  when others =>
                     Note ("replace-all");
                     declare
                        Before : constant Natural := Count_Matches (B, Pattern);
                     begin
                        Replace_All (B, Pattern, By, N);
                        if N /= Before then
                           Fail ("replace all replaced a different count");
                        end if;
                     end;
               end case;
            end;
         when others =>
            Note ("leave-last-block");
            Caret (P, Cursor (B), X, Y, H, Found);
            Leave_Last_Block (B);
      end case;
   end Step;

   procedure Check is
      S           : constant String := Text (B);
      First, Last : Natural;
      Found       : Boolean;
      X, Y        : Integer;
      H           : Natural;
   begin
      if not Valid_UTF8 (S) then
         Fail ("not UTF-8");
      end if;
      if not Between (S, Cursor (B)) or else not Between (S, Anchor (B)) then
         Fail ("the cursor or the anchor inside a character, or past the end");
      end if;
      Read_And_Lay_Out;
      Caret (P, Cursor (B), X, Y, H, Found);
      Char_Before (P, Cursor (B), First, Last, Found);
      if Found and then (First < 1 or else Last > S'Length or else First > Last) then
         Fail ("Char_Before out of the text");
      end if;
      Char_After (P, Cursor (B), First, Last, Found);
      if Found and then (First < 1 or else Last > S'Length or else First > Last) then
         Fail ("Char_After out of the text");
      end if;
      if Can_Undo (B) then
         declare
            Was : constant String := S;
            Was_At : constant Natural := Cursor (B);
         begin
            Undo (B);
            Redo (B);
            if Text (B) /= Was or else Cursor (B) /= Was_At then
               Fail ("Undo then Redo did not give the text back");
            end if;
         end;
      end if;
   end Check;

begin
   Dice.Reset (G, Seed);
   Prepare (P, 16);
   for E in 1 .. Episodes loop
      declare
         Start : constant String := To_String (Starts (Starts'First + Roll (Starts'Length)));
      begin
         Load (B, Start);
         Log := Null_Unbounded_String;
         Read_And_Lay_Out;
         for K in 1 .. Steps loop
            begin
               Step;
               Check;
               Done := Done + 1;
            exception
               when Failed =>
                  Put_Line ("seed" & Seed'Image & ", episode" & E'Image & ", step" & K'Image);
                  Set_Exit_Status (Ada.Command_Line.Failure);
                  return;
               when X : others =>
                  Put_Line ("FAIL: raised " & Ada.Exceptions.Exception_Information (X));
                  Put_Line ("steps:" & To_String (Log));
                  Put_Line ("text: [" & Text (B) & "] cursor" & Cursor (B)'Image);
                  Put_Line ("seed" & Seed'Image & ", episode" & E'Image & ", step" & K'Image);
                  Set_Exit_Status (Ada.Command_Line.Failure);
                  return;
            end;
         end loop;
         declare
            Final : constant String := Text (B);
            Back  : Natural := 0;
         begin
            while Can_Undo (B) loop
               Undo (B);
               Back := Back + 1;
            end loop;
            if Text (B) /= Start or else Modified (B) then
               Fail ("undoing every step did not give back the start (episode" & E'Image & ")");
            end if;
            for K in 1 .. Back loop
               Redo (B);
            end loop;
            if Text (B) /= Final then
               Fail ("redoing every step did not give back the end (episode" & E'Image & ")");
            end if;
         exception
            when Failed =>
               Set_Exit_Status (Ada.Command_Line.Failure);
               return;
         end;
      end;
   end loop;
   Put_Line ("random edits passed:" & Done'Image & " steps," & Episodes'Image & " episodes, seed" & Seed'Image);
end Test_Random_Edits;
