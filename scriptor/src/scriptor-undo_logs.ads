--  Undo and redo as a log of changes. A change keeps only what it took
--  away and what it put in (not the whole text), so undoing a step in a
--  long document costs what the step changed. A step is one or more
--  changes, undone together: a run of typing, or an edit with the
--  preparation before it. Proved free of run-time errors; that undoing
--  gives back the text exactly is tested (scriptor/tests/random).
with Scriptor.Texts; use Scriptor.Texts;

package Scriptor.Undo_Logs with SPARK_Mode is

   Most_Steps   : constant := 1000;               --  the oldest are forgotten past these
   Most_Changes : constant := 16_384;
   Most_Bytes   : constant := 64 * 1024 * 1024;   --  of what the changes took away and put in
   Least_Steps  : constant := 10;                 --  kept however long they are

   --  Where the cursor was, and which text it was (an edit count).
   type Mark is record
      Cursor, Anchor, Version : Natural := 0;
   end record;

   type Log is limited private;

   procedure Clear (L : in out Log);

   function Can_Undo (L : Log) return Boolean;
   function Can_Redo (L : Log) return Boolean;
   function Steps (L : Log) return Natural;   --  that can be undone

   --  A new step, the text and cursor being Before; what could be redone
   --  is forgotten, and the oldest steps when there are too many.
   procedure Start_Step (L : in out Log; Before : Mark);

   --  The text's bytes First + 1 .. Last, Removed, become Inserted: part
   --  of the step last started. Typing on after the change before it, in
   --  the same step, joins it.
   procedure Record_Change (L : in out Log; First : Natural; Removed, Inserted : String)
   with Pre => Removed'Length <= Max_Length and then Inserted'Length <= Max_Length;

   --  The last step undone in T, which is the text as Here says; Back_To
   --  is where the cursor was before it.
   procedure Undo (L : in out Log; T : in out Text; Here : Mark; Back_To : out Mark)
   with Pre => Can_Undo (L);

   --  The last step undone, done again; Forward_To is where its undoing
   --  found the cursor.
   procedure Redo (L : in out Log; T : in out Text; Here : Mark; Forward_To : out Mark)
   with Pre => Can_Redo (L);

private

   type Change is record
      First    : Natural := 0;   --  where in the text
      At_Pool  : Natural := 0;   --  where in the pool: Removed, then Inserted
      Removed  : Natural := 0;   --  lengths
      Inserted : Natural := 0;
   end record;

   type Step is record
      First_Change : Positive := 1;
      Before       : Mark;
      After        : Mark;
   end record;

   type Change_Array is array (1 .. Most_Changes) of Change;
   type Step_Array is array (1 .. Most_Steps) of Step;

   --  Steps 1 .. Now are done, Now + 1 .. Count undone (and can be done
   --  again); a step's changes run from its First_Change to the next
   --  step's, or to Change_Count.
   type Log is limited record
      Pool         : Text;
      Changes      : Change_Array;
      Change_Count : Natural := 0;
      Steps        : Step_Array;
      Count        : Natural := 0;
      Now          : Natural := 0;
   end record
   with Type_Invariant => Valid (Log);
   --  The rest (a step's changes in order, each in the pool) holds by
   --  construction and is checked where it is used, so a log that broke
   --  it could only fail to undo, never index outside itself.

   function Valid (L : Log) return Boolean
   is (L.Now <= L.Count and then L.Count <= Most_Steps and then L.Change_Count <= Most_Changes);

   function Can_Undo (L : Log) return Boolean is (L.Now > 0);
   function Can_Redo (L : Log) return Boolean is (L.Now < L.Count);
   function Steps (L : Log) return Natural is (L.Now);

end Scriptor.Undo_Logs;
