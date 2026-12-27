with Libellus.Classes; use Libellus.Classes;

package body Libellus.Link_Syntax with SPARK_Mode is

   --  Spaces and tabs, at most one line feed, spaces and tabs.
   procedure Skip_Spaces_Newline (S : String; I : in out Positive; Last : Natural) is
      Start : constant Positive := I with Ghost;
   begin
      while I <= Last and then S (I) in ' ' | ASCII.HT loop
         pragma Loop_Invariant (I in Start .. Last);
         pragma Loop_Variant (Increases => I);
         I := I + 1;
      end loop;
      if I <= Last and then S (I) = ASCII.LF then
         I := I + 1;
         while I <= Last and then S (I) in ' ' | ASCII.HT loop
            pragma Loop_Invariant (I in Start + 1 .. Last);
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
      end if;
   end Skip_Spaces_Newline;

   procedure Destination (S : String; I : in out Positive; Last : Natural; First_D : out Positive;
                          Last_D : out Natural; Ok : out Boolean)
   is
      Start : constant Positive := I;
   begin
      Ok := False;
      First_D := I;
      Last_D := I - 1;
      if I <= Last and then S (I) = '<' then
         I := I + 1;
         First_D := I;
         while I <= Last loop
            pragma Loop_Invariant (I in Start + 1 .. Last and then First_D = Start + 1 and then not Ok);
            pragma Loop_Variant (Increases => I);
            case S (I) is
               when '>' =>
                  Last_D := I - 1;
                  I := I + 1;
                  Ok := True;
                  return;
               when '<' | ASCII.LF =>
                  I := Start;
                  return;
               when '\' =>
                  I := I + (if I < Last and then Is_ASCII_Punctuation (S (I + 1)) then 2 else 1);
               when others =>
                  I := I + 1;
            end case;
         end loop;
         I := Start;
         return;
      end if;
      declare
         Depth : Natural := 0;
      begin
         while I <= Last loop
            pragma Loop_Invariant (I in Start .. Last and then Depth <= 32);
            pragma Loop_Variant (Increases => I);
            declare
               Ch : constant Character := S (I);
            begin
               exit when Ch = ' ' or else Character'Pos (Ch) < 32 or else Character'Pos (Ch) = 127;
               if Ch = '\' and then I < Last and then Is_ASCII_Punctuation (S (I + 1)) then
                  I := I + 2;
               elsif Ch = '(' then
                  if Depth = 32 then
                     I := Start;
                     return;
                  end if;
                  Depth := Depth + 1;
                  I := I + 1;
               elsif Ch = ')' then
                  exit when Depth = 0;
                  Depth := Depth - 1;
                  I := I + 1;
               else
                  I := I + 1;
               end if;
            end;
         end loop;
         if Depth /= 0 or else (I = Start and then not (I <= Last and then S (I) = ')')) then
            I := Start;
            return;
         end if;
         First_D := Start;
         Last_D := I - 1;
         Ok := True;
      end;
   end Destination;

   procedure Title (S : String; I : in out Positive; Last : Natural; First_T : out Positive; Last_T : out Natural;
                    Ok : out Boolean)
   is
      Start : constant Positive := I;
      Close : Character;
   begin
      Ok := False;
      First_T := I;
      Last_T := I - 1;
      if I > Last or else S (I) not in '"' | ''' | '(' then
         return;
      end if;
      Close := (if S (I) = '(' then ')' else S (I));
      I := I + 1;
      First_T := I;
      while I <= Last loop
         pragma Loop_Invariant (I in Start + 1 .. Last and then First_T = Start + 1 and then not Ok);
         pragma Loop_Variant (Increases => I);
         if S (I) = Close then
            Last_T := I - 1;
            I := I + 1;
            Ok := True;
            return;
         elsif S (I) = '(' and then Close = ')' then
            exit;
         elsif S (I) = '\' and then I < Last and then Is_ASCII_Punctuation (S (I + 1)) then
            I := I + 2;
         else
            I := I + 1;
         end if;
      end loop;
      I := Start;
      First_T := Start;
      Last_T := Start - 1;
   end Title;

   function Label_Length (S : String; I : Positive; Last : Natural) return Natural is
      J : Positive;
   begin
      if I > Last or else S (I) /= '[' then
         return 0;
      end if;
      J := I + 1;
      while J <= Last loop
         pragma Loop_Invariant (J in I + 1 .. Last and then J - I <= Max_Label + 1);
         pragma Loop_Variant (Increases => J);
         case S (J) is
            when ']' =>
               return (if J - I - 1 > Max_Label then 0 else J - I + 1);
            when '[' =>
               return 0;
            when '\' =>
               J := J + (if J < Last and then Is_ASCII_Punctuation (S (J + 1)) then 2 else 1);
            when others =>
               J := J + 1;
         end case;
         exit when J - I > Max_Label + 1;
      end loop;
      return 0;
   end Label_Length;

   procedure Read_Definition (S : String; First : Positive; Last : Natural; D : out Definition; Ok : out Boolean) is
      N           : constant Natural := Label_Length (S, First, Last);
      I           : Positive;
      Dest_Start  : Positive;
      Dest_End    : Positive;
      Blank_Label : Boolean := True;
      Found       : Boolean;
   begin
      D := (Label_First | Dest_First | Title_First => First, Label_Last | Dest_Last | Title_Last => First - 1,
            Has_Title => False, Next => First + 1);
      Ok := False;
      if N < 2 then
         return;
      end if;
      for K in First + 1 .. First + N - 2 loop
         if S (K) not in ' ' | ASCII.HT | ASCII.LF then
            Blank_Label := False;
         end if;
      end loop;
      if Blank_Label then
         return;
      end if;
      D.Label_First := First + 1;
      D.Label_Last := First + N - 2;
      I := First + N;
      if I > Last or else S (I) /= ':' then
         return;
      end if;
      I := I + 1;
      Skip_Spaces_Newline (S, I, Last);
      Dest_Start := I;
      Destination (S, I, Last, D.Dest_First, D.Dest_Last, Found);
      --  A definition's destination is empty only in angle brackets.
      if not Found or else (D.Dest_Last < D.Dest_First and then (Dest_Start > Last or else S (Dest_Start) /= '<')) then
         return;
      end if;
      Dest_End := I;
      --  A title, after at least one space, tab or line feed, with nothing
      --  but spaces and tabs after it on its line.
      declare
         J : Positive := I;
      begin
         Skip_Spaces_Newline (S, J, Last);
         if J > I then
            Title (S, J, Last, D.Title_First, D.Title_Last, Found);
            if Found then
               while J <= Last and then S (J) in ' ' | ASCII.HT loop
                  pragma Loop_Invariant (J in Dest_End + 1 .. Last);
                  pragma Loop_Variant (Increases => J);
                  J := J + 1;
               end loop;
               if J > Last or else S (J) = ASCII.LF then
                  D.Has_Title := True;
                  I := J;
               end if;
            end if;
            if not D.Has_Title then
               D.Title_First := First;
               D.Title_Last := First - 1;
            end if;
         end if;
      end;
      if not D.Has_Title then
         I := Dest_End;
         while I <= Last and then S (I) in ' ' | ASCII.HT loop
            pragma Loop_Invariant (I in Dest_End .. Last);
            pragma Loop_Variant (Increases => I);
            I := I + 1;
         end loop;
         if I <= Last and then S (I) /= ASCII.LF then
            return;
         end if;
      end if;
      D.Next := (if I <= Last then I + 1 else Last + 1);   --  past the line feed
      Ok := True;
   end Read_Definition;

end Libellus.Link_Syntax;
