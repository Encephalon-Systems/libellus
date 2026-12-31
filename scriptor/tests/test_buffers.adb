--  The editing buffer alone: what each key does to the text.
with Ada.Text_IO;     use Ada.Text_IO;
with Ada.Command_Line;
with Scriptor.Buffers; use Scriptor.Buffers;

procedure Test_Buffers is
   Failed : Natural := 0;
   Passed : Natural := 0;
   LF     : constant Character := Character'Val (10);

   procedure Check (What : String; Ok : Boolean) is
   begin
      if Ok then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
         Put_Line ("FAIL " & What);
      end if;
   end Check;

   B : Buffer;
begin
   Load (B, "");
   Insert (B, "a");
   Insert (B, "b");
   Insert (B, "c");
   Check ("typed", Text (B) = "abc" and then Cursor (B) = 3 and then Modified (B));
   Undo (B);
   Check ("typing is one undo step", Text (B) = "" and then not Modified (B));
   Redo (B);
   Check ("redo", Text (B) = "abc" and then Cursor (B) = 3 and then Modified (B));
   Mark_Saved (B);
   Check ("saved", not Modified (B));
   Backspace (B);
   Check ("backspace", Text (B) = "ab" and then Modified (B));
   Undo (B);
   Check ("undo to the saved text is not modified", Text (B) = "abc" and then not Modified (B));

   --  UTF-8: whole characters.
   Load (B, "é€x");   --  2 + 3 + 1 bytes
   Right (B);
   Check ("right over a 2-byte character", Cursor (B) = 2);
   Right (B);
   Check ("right over a 3-byte character", Cursor (B) = 5);
   Backspace (B);
   Check ("backspace a 3-byte character", Text (B) = "éx" and then Cursor (B) = 2);
   Left (B);
   Check ("left over a 2-byte character", Cursor (B) = 0);
   Place (B, 1);
   Check ("a click inside a character lands at its start", Cursor (B) = 0);
   Delete (B);
   Check ("delete a 2-byte character", Text (B) = "x");

   --  Lines and the column kept.
   Load (B, "one" & LF & "a" & LF & "three");
   Line_End (B);
   Check ("line end", Cursor (B) = 3);
   Down (B);
   Check ("down to a shorter line", Cursor (B) = 5 and then Line_Of (B, Cursor (B)) = 2);
   Down (B);
   Check ("down keeps the column", Cursor (B) = 9 and then Column_Of (B, Cursor (B)) = 3);
   Up (B, 5);
   Check ("up past the top", Cursor (B) = 0);
   Check ("lines", Line_Count (B) = 3 and then Line_First (B, 3) = 6 and then Line_Last (B, 3) = 11);
   Load (B, "ab" & Character'Val (13) & LF & "c");
   Line_End (B);
   Check ("a line ending CR LF ends before the CR", Cursor (B) = 2);

   --  Selection.
   Load (B, "hello world");
   Right (B, Extend => True);
   Right (B, Extend => True);
   Check ("selected", Selected (B) = "he");
   Insert (B, "J");
   Check ("typing replaces the selection", Text (B) = "Jllo world");
   Select_All (B);
   Check ("select all", Selected (B) = "Jllo world");
   Cut (B);
   Check ("cut", Text (B) = "" and then not Has_Selection (B));
   Undo (B);
   Check ("undo the cut", Text (B) = "Jllo world");
   Load (B, "abc");
   Text_End (B);
   Left (B, Extend => True);
   Left (B);
   Check ("left ends a selection at its start", Cursor (B) = 2 and then not Has_Selection (B));

   --  Undo after a move is a step of its own.
   Load (B, "");
   Insert (B, "ab");
   Left (B);
   Insert (B, "c");
   Check ("typed", Text (B) = "acb");
   Undo (B);
   Check ("undo after a move", Text (B) = "ab");
   Insert (B, "x");
   Redo (B);
   Check ("a change forgets redo", Text (B) = "axb");

   --  The toolbar's formats.
   Load (B, "Title" & LF & "text");
   Set_Heading (B, 1);
   Check ("heading 1", Text (B) = "# Title" & LF & "text" and then Heading_Of (B) = 1);
   Set_Heading (B, 3);
   Check ("heading 1 to 3", Text (B) = "### Title" & LF & "text");
   Set_Heading (B, 0);
   Check ("back to a paragraph", Text (B) = "Title" & LF & "text");
   Undo (B);
   Check ("a format is one undo step", Text (B) = "### Title" & LF & "text");

   Load (B, "- one" & LF & "2. two" & LF & "three");
   Check ("a bullet is known", In_List (B, Bullets) and then not In_List (B, Numbers));
   Down (B);
   Check ("a number is known", In_List (B, Numbers) and then not In_List (B, Bullets));
   Down (B);
   Check ("a paragraph is no list", not In_List (B, Bullets) and then not In_List (B, Numbers));

   --  Nested lists.
   Load (B, "- fruit" & LF & "  - apple" & LF & "    - cox" & LF & "- veg");
   Down (B);
   Down (B);
   Check ("an item four spaces in is an item", In_List (B, Bullets));
   Load (B, "para" & LF & LF & "    - code");
   Text_End (B);
   Check ("four spaces in, outside a list, is code", not In_List (B, Bullets));
   Load (B, "- a" & LF & "- b");
   Check ("the first item cannot nest", not Can_Indent (B) and then not Can_Outdent (B));
   Text_End (B);
   Indent_Item (B);
   Check ("tab nests an item", Text (B) = "- a" & LF & "  - b" and then Cursor (B) = Length (B));
   Outdent_Item (B);
   Check ("shift+tab takes it up", Text (B) = "- a" & LF & "- b" and then Cursor (B) = Length (B));
   Load (B, "- a" & LF & "- b" & LF & "  - c");
   Down (B);
   Indent_Item (B);
   Check ("what is under it goes too", Text (B) = "- a" & LF & "  - b" & LF & "    - c");
   Load (B, "1. a" & LF & "2. b");
   Text_End (B);
   Indent_Item (B);
   Check ("a nested numbered list begins at 1", Text (B) = "1. a" & LF & "   1. b");
   Load (B, "- a" & LF & "  - b" & LF & "    - c");
   Down (B);
   Make_List (B, Numbers);
   Check ("numbers on a nested item keep it nested", Text (B) = "- a" & LF & "  1. b" & LF & "     - c");
   Load (B, "- a" & LF & "  - b" & LF & "    - c" & LF & "- d");
   Down (B);
   Remove_List (B);
   Check ("no list: a paragraph, what was under it a list",
          Text (B) = "- a" & LF & LF & "b" & LF & LF & "- c" & LF & "- d");
   Load (B, "- a" & LF & "  - b");
   Text_End (B);
   Page_Enter (B);
   Check ("enter in a nested list", Text (B) = "- a" & LF & "  - b" & LF & "  - ");
   Page_Enter (B);
   Check ("enter on an empty nested item: up a level", Text (B) = "- a" & LF & "  - b" & LF & "- ");
   Load (B, "- a" & LF & "  - b" & LF & "    - c");
   Text_End (B);
   Page_Enter (B);
   Check ("enter two levels in", Text (B) = "- a" & LF & "  - b" & LF & "    - c" & LF & "    - ");
   Load (B, "- a" & LF & "  - b");
   Text_End (B);
   Left (B);
   Check ("at a nested item's text", At_Block_Start (B));
   Join_Back (B);
   Check ("backspace there: up a level", Text (B) = "- a" & LF & "- b");

   Load (B, "one" & LF & "two" & LF & LF & "three");
   Select_All (B);
   Toggle_List (B, Bullets);
   Check ("bullets, the blank line left", Text (B) = "- one" & LF & "- two" & LF & LF & "- three");
   Toggle_List (B, Numbers);
   Check ("bullets to numbers", Text (B) = "1. one" & LF & "2. two" & LF & LF & "3. three");
   Toggle_List (B, Numbers);
   Check ("numbers off", Text (B) = "one" & LF & "two" & LF & LF & "three");
   Load (B, "# Head");
   Toggle_List (B, Bullets);
   Check ("a heading to an item", Text (B) = "- Head");

   Load (B, "a" & LF & "b" & LF & "c");
   Down (B);
   Down (B, Extend => True);
   Check ("selection to a line's start", Selected (B) = "b" & LF);
   Toggle_Quote (B);
   Check ("only the touched line is quoted", Text (B) = "a" & LF & "> b" & LF & "c");
   Toggle_Quote (B);
   Check ("quote off", Text (B) = "a" & LF & "b" & LF & "c");

   Load (B, "say hello there");
   Place (B, 6);
   Toggle_Inline (B, Strong);
   Check ("bold: the word at the cursor, the cursor where it was in it",
          Text (B) = "say **hello** there" and then Cursor (B) = 8 and then not Has_Selection (B));
   Check ("bold is known", Inline_Mark (B, Strong) and then not Inline_Mark (B, Emphasis));
   Toggle_Inline (B, Emphasis);
   Check ("bold and italic", Text (B) = "say ***hello*** there");
   Check ("both known", Inline_Mark (B, Strong) and then Inline_Mark (B, Emphasis));
   Toggle_Inline (B, Strong);
   Check ("bold off, italic kept", Text (B) = "say *hello* there");
   Toggle_Inline (B, Emphasis);
   Check ("italic off", Text (B) = "say hello there");
   Load (B, "a b c");
   Select_All (B);
   Toggle_Inline (B, Code);
   Check ("code over a selection", Text (B) = "`a b c`" and then Selected (B) = "a b c");
   Load (B, "x ");
   Text_End (B);
   Toggle_Inline (B, Strong);
   Insert (B, "y");
   Check ("bold with nothing selected: type inside", Text (B) = "x **y**");
   Load (B, "go  ");
   Select_All (B);
   Toggle_Inline (B, Emphasis);
   Check ("spaces at the ends stay outside", Text (B) = "*go*  ");

   Load (B, "");
   Insert_Link (B, "https://example.org");
   Check ("a link: the address its text", Text (B) = "[https://example.org](https://example.org)"
          and then Cursor (B) = Length (B));
   Load (B, "home page");
   Select_All (B);
   Insert_Link (B, "my notes.md");
   Check ("a link: the selection its text, an address with a space", Text (B) = "[home page](<my notes.md>)");
   Load (B, "");
   Insert_Picture (B, "pictures/cat.png");
   Check ("a picture: the file's name describes it", Text (B) = "![cat](pictures/cat.png)");
   Load (B, "see [1]");
   Select_All (B);
   Insert_Link (B, "x");
   Check ("brackets in a link's text", Text (B) = "[see \[1\]](x)");
   Load (B, "say *hi*");
   Text_End (B);
   Left (B);
   Page_Enter (B);
   Check ("enter after a formatted word: after its marks", Text (B) = "say *hi*" & LF & LF);

   Load (B, "x = 1");
   Toggle_Code_Block (B);
   Check ("a code block", Text (B) = "```" & LF & "x = 1" & LF & "```");
   Select_All (B);
   Toggle_Code_Block (B);
   Check ("code block off", Text (B) = "x = 1");

   Load (B, "para");
   Text_End (B);
   Insert_Rule (B);
   Check ("a rule after a paragraph, a blank line between",
          Text (B) = "para" & LF & LF & "---" & LF and then Cursor (B) = Length (B));
   Load (B, "");
   Insert_Rule (B);
   Check ("a rule alone", Text (B) = "---" & LF);

   --  Undo keeps what each step changed, not the whole text: a long
   --  document's small edits are all kept; steps that each rewrite 2 MB
   --  are kept to 64 MB, or the last 10.
   declare
      Long  : constant String (1 .. 2 * 1024 * 1024) := [others => 'x'];
      Other : constant String (1 .. 2 * 1024 * 1024) := [others => 'y'];
      Steps : Natural := 0;
   begin
      Load (B, "");
      Insert (B, Long);
      for K in 1 .. 40 loop
         Insert (B, "" & LF);
      end loop;
      while Can_Undo (B) loop
         Undo (B);
         Steps := Steps + 1;
      end loop;
      Check ("small edits of a long text are all kept", Steps = 41 and then Text (B) = "");
      Load (B, Long);
      for K in 1 .. 40 loop
         Select_All (B);
         Insert (B, (if K mod 2 = 1 then Other else Long));
      end loop;
      Steps := 0;
      while Can_Undo (B) loop
         Undo (B);
         Steps := Steps + 1;
      end loop;
      Check ("rewrites of a long text keep to 64 MB", Steps in 10 .. 17 and then Text (B) = Long);
      Load (B, "");
      for K in 1 .. 1200 loop
         Insert (B, "" & LF);
      end loop;
      Steps := 0;
      while Can_Undo (B) loop
         Undo (B);
         Steps := Steps + 1;
      end loop;
      Check ("a short text keeps 1000 steps", Steps = 1000);
   end;

   --  Lists indented with tabs: a tab goes to the next multiple of 4.
   Load (B, "- a" & LF & ASCII.HT & "- tabbed");
   Text_End (B);
   Check ("a tab-indented item is an item", In_List (B, Bullets) and then Can_Outdent (B));
   Page_Enter (B);
   Check ("Enter after a tab-indented item", Text (B) = "- a" & LF & "    - tabbed" & LF & "    - "
          and then Cursor (B) = Length (B));
   Undo (B);
   Check ("one undo restores the tabs", Text (B) = "- a" & LF & ASCII.HT & "- tabbed");
   Load (B, "- a" & LF & ASCII.HT & "- b" & LF & ASCII.HT & "  more of b");
   Text_End (B);
   Up (B);
   Outdent_Item (B);
   Check ("outdent a tab-indented item with its text", Text (B) = "- a" & LF & "- b" & LF & "  more of b");
   Load (B, "```" & LF & ASCII.HT & "code" & LF & "```" & LF & "- a" & LF & "- b");
   Text_End (B);
   Indent_Item (B);
   Check ("fenced code keeps its tabs", Text (B) = "```" & LF & ASCII.HT & "code" & LF & "```" & LF & "- a" & LF
          & "  - b");

   --  Bold and italic around a longer phrase.
   Load (B, "**bold and marked** after");
   Text_Start (B);
   for K in 1 .. 8 loop
      Right (B);
   end loop;
   Check ("in the middle of a bold phrase", Inline_Mark (B, Strong) and then not Inline_Mark (B, Emphasis));
   Toggle_Inline (B, Strong);
   Check ("bold off from its ends", Text (B) = "bold and marked after" and then Cursor (B) = 6);
   Load (B, "**a** b **c**");
   Text_Start (B);
   for K in 1 .. 6 loop
      Right (B);
   end loop;
   Check ("between two bold words is not bold", not Inline_Mark (B, Strong));
   Load (B, "*one two* three");
   Text_Start (B);
   for K in 1 .. 6 loop
      Right (B);
   end loop;
   Check ("in the middle of an italic phrase", Inline_Mark (B, Emphasis) and then not Inline_Mark (B, Strong));
   Toggle_Inline (B, Emphasis);
   Check ("italic off from its ends", Text (B) = "one two three");
   Load (B, "***both of them***");
   Text_Start (B);
   for K in 1 .. 9 loop
      Right (B);
   end loop;
   Check ("bold and italic both", Inline_Mark (B, Strong) and then Inline_Mark (B, Emphasis));
   Toggle_Inline (B, Emphasis);
   Check ("italic off, bold kept", Text (B) = "**both of them**");

   --  Highlight, underline and strike: inline HTML.
   Load (B, "a word here");
   Select_All (B);
   Toggle_Tag (B, Highlight);
   Check ("highlight: <mark>", Text (B) = "<mark>a word here</mark>" and then Selected (B) = "a word here");
   Check ("highlight is known", Tag_Mark (B, Highlight) and then not Tag_Mark (B, Underline));
   Toggle_Tag (B, Highlight);
   Check ("highlight off", Text (B) = "a word here" and then Selected (B) = "a word here");
   Load (B, "a word here");
   Text_Start (B);
   Right (B);
   Right (B);
   Right (B);
   Toggle_Tag (B, Underline);
   Check ("underline the word at the cursor", Text (B) = "a <u>word</u> here" and then Cursor (B) = 6
          and then not Has_Selection (B));
   Toggle_Tag (B, Strike);
   Check ("strike it too", Text (B) = "a <u><s>word</s></u> here" and then Tag_Mark (B, Underline)
          and then Tag_Mark (B, Strike));
   Toggle_Tag (B, Underline);
   Check ("underline off, strike kept", Text (B) = "a <s>word</s> here");
   Load (B, "<mark>two words</mark> after");
   Text_Start (B);
   for K in 1 .. 7 loop
      Right (B);
   end loop;
   Check ("inside a longer highlight", Tag_Mark (B, Highlight));
   Toggle_Tag (B, Highlight);
   Check ("its tags go", Text (B) = "two words after");
   Load (B, "<mark>x</mark> y <mark>z</mark>");
   Text_Start (B);
   for K in 1 .. 16 loop
      Right (B);
   end loop;
   Check ("between two highlights is not one", not Tag_Mark (B, Highlight));
   Load (B, "say <u>hi</u>");
   Text_End (B);
   for K in 1 .. 4 loop
      Left (B);
   end loop;
   Page_Enter (B);
   Check ("enter before a closing tag: after it", Text (B) = "say <u>hi</u>" & LF & LF);

   --  On the page.
   Load (B, "First");
   Text_End (B);
   Page_Enter (B);
   Insert (B, "Second");
   Check ("enter: a new paragraph", Text (B) = "First" & LF & LF & "Second");
   Load (B, "- one");
   Text_End (B);
   Page_Enter (B);
   Insert (B, "two");
   Check ("enter: a new item", Text (B) = "- one" & LF & "- two");
   Page_Enter (B);
   Page_Enter (B);
   Check ("enter on an empty item ends the list", Text (B) = "- one" & LF & "- two" & LF & LF
          and then Cursor (B) = Length (B));
   Load (B, "9. nine");
   Text_End (B);
   Page_Enter (B);
   Check ("enter: the next number", Text (B) = "9. nine" & LF & "10. ");
   Load (B, "```" & LF & "x");
   Text_End (B);
   Page_Enter (B);
   Check ("enter in code: a line of code", Text (B) = "```" & LF & "x" & LF);
   Load (B, "# Title");
   Line_End (B);
   Line_Start (B);
   Right (B);
   Right (B);
   Check ("after a heading's marks is a block's start", At_Block_Start (B));
   Join_Back (B);
   Check ("backspace there: a paragraph", Text (B) = "Title");
   Load (B, "One." & LF & LF & "- Two");
   Down (B);
   Down (B);
   Line_Start (B);
   Check ("at a line's start", At_Block_Start (B));
   Join_Back (B);
   Check ("joined up", Text (B) = "One.- Two");
   Load (B, "One." & LF & LF & "## Two");
   Line_End (B);
   Check ("at a line's end", At_Line_End (B));
   Join_Forward (B);
   Check ("delete brings the next text up, without its marks", Text (B) = "One.Two");

   Load (B, "a" & LF & LF);
   Text_End (B);
   Toggle_List (B, Bullets);
   Check ("bullets on an empty line begin a list", Text (B) = "a" & LF & LF & "- ");
   Toggle_Quote (B);
   Check ("a quote on an empty item", Text (B) = "a" & LF & LF & "> - ");

   Load (B, "- a" & LF & "- b");
   Down (B);
   Line_Start (B);
   Right (B);
   Right (B);
   Join_Back (B);
   Check ("an item's bullet taken away: a paragraph of its own",
          Text (B) = "- a" & LF & LF & "b" and then Cursor (B) = 5);

   Load (B, "plain words");
   Text_End (B);
   Toggle_Inline (B, Emphasis);
   Check ("italic on the word at the cursor: the cursor stays", Text (B) = "plain *words*"
          and then not Has_Selection (B) and then Cursor (B) = 12);
   Toggle_Inline (B, Emphasis);
   Check ("and off again", Text (B) = "plain words" and then Cursor (B) = 11);
   Load (B, "```" & LF & "x" & LF & LF & "```");
   Down (B);
   Down (B);
   Page_Enter (B);
   Insert (B, "after");
   Check ("enter on an empty line at the code's end leaves it",
          Text (B) = "```" & LF & "x" & LF & "```" & LF & LF & "after");
   Load (B, "```" & LF & "x" & LF & "```");
   Leave_Last_Block (B);
   Insert (B, "after");
   Check ("down past a code block at the end", Text (B) = "```" & LF & "x" & LF & "```" & LF & LF & "after");
   Load (B, "> a" & LF & ">" & LF & "> ");
   Text_End (B);
   Page_Enter (B);
   Check ("ending a quote takes its empty line too", Text (B) = "> a" & LF & LF);

   Load (B, "a" & LF & LF & "Read ");
   Right (B);
   Text_End (B, Extend => True);
   Insert_Link (B, "x");
   Check ("line ends at a selection's start stay outside", Text (B) = "a" & LF & LF & "[Read](x) ");

   --  Finding and replacing.
   declare
      Found : Boolean;
      N     : Natural;
      E_Acute : constant String := Character'Val (16#C3#) & Character'Val (16#A9#);   --  é
   begin
      Load (B, "The cat sat. THE end, the" & LF & "theme.");
      Find (B, "the", 0, False, Found);
      Check ("find: the first, either case", Found and then Selection_First (B) = 0 and then Selection_Last (B) = 3);
      Check ("find: four in all", Count_Matches (B, "the") = 4 and then Match_Number (B, "the") = 1);
      Find_Next (B, "the", False, Found);
      Check ("find next", Found and then Selection_First (B) = 13 and then Match_Number (B, "the") = 2);
      Find_Next (B, "the", False, Found);
      Find_Next (B, "the", False, Found);
      Check ("find next: across a line", Found and then Selection_First (B) = 26);
      Find_Next (B, "the", False, Found);
      Check ("find next: round to the start", Found and then Selection_First (B) = 0);
      Find_Next (B, "the", True, Found);
      Check ("find back: round to the end", Found and then Selection_First (B) = 26);
      Find_Next (B, "the", True, Found);
      Check ("find back", Found and then Selection_First (B) = 22);
      Find (B, "dog", 0, False, Found);
      Check ("not found: the selection stays", not Found and then Selection_First (B) = 22
             and then Count_Matches (B, "dog") = 0);
      Find (B, "", 0, False, Found);
      Check ("an empty pattern is not found", not Found and then Count_Matches (B, "") = 0);
      Check ("finding changes nothing", not Modified (B) and then not Can_Undo (B));

      Load (B, "caf" & E_Acute & " cafe");
      Check ("a match does not end inside a character",
             Count_Matches (B, "caf") = 2 and then Count_Matches (B, "caf" & Character'Val (16#C3#)) = 0);
      Check ("a pattern starting inside a character is never found",
             Count_Matches (B, [1 => Character'Val (16#A9#)]) = 0);
      Check ("accents match only themselves", Count_Matches (B, "CAF" & E_Acute) = 1);

      Load (B, "a a a");
      Find (B, "a", 0, False, Found);
      Replace_Found (B, "a", "bb", Found);
      Check ("replace: this one, then the next is found",
             Text (B) = "bb a a" and then Found and then Selection_First (B) = 3);
      Replace_Found (B, "a", "bb", Found);
      Replace_Found (B, "a", "bb", Found);
      Check ("replace: each in turn", Text (B) = "bb bb bb" and then not Found);
      Undo (B);
      Check ("replace: one step each", Text (B) = "bb bb a");

      Load (B, "one two one two one");
      Replace_All (B, "ONE", "1", N);
      Check ("replace all", Text (B) = "1 two 1 two 1" and then N = 3);
      Undo (B);
      Check ("replace all: one step", Text (B) = "one two one two one" and then not Modified (B));
      Redo (B);
      Check ("replace all: redone", Text (B) = "1 two 1 two 1");
      Load (B, "aaa");
      Replace_All (B, "aa", "a", N);
      Check ("replace all: never inside what it put in", Text (B) = "aa" and then N = 1);
      Load (B, "x yy");
      Replace_All (B, "y", "", N);
      Check ("replace all: with nothing", Text (B) = "x " and then N = 2);
      Load (B, "abc");
      Replace_All (B, "z", "q", N);
      Check ("replace all: none, nothing to undo", N = 0 and then not Can_Undo (B));
      Load (B, "ab ab tail");
      Replace_All (B, "ab", "xyz", N);
      Check ("replace all: the rest kept", Text (B) = "xyz xyz tail");
   end;

   Put_Line ("buffer checks passed:" & Passed'Image & " of" & Natural'Image (Passed + Failed));
   if Failed > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Test_Buffers;
