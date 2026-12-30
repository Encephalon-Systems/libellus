package body Libellus.Markup with SPARK_Mode is

   function Is_Space (C : Character) return Boolean is
     (C in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF);

   function Is_Letter (C : Character) return Boolean is (C in 'a' .. 'z' | 'A' .. 'Z');

   function Lower (C : Character) return Character is
     (if C in 'A' .. 'Z' then Character'Val (Character'Pos (C) + 32) else C);

   --  S (From .. To) is Word, ignoring ASCII case.
   function Is_Word (S : String; From : Positive; To : Natural; Word : String) return Boolean
   with Pre => From in S'Range and then To <= S'Last and then Word'Length <= 16
   is
   begin
      if To < From or else To - From + 1 /= Word'Length then
         return False;
      end if;
      for K in 0 .. Word'Length - 1 loop
         if Lower (S (From + K)) /= Word (Word'First + K) then
            return False;
         end if;
      end loop;
      return True;
   end Is_Word;

   function Name_Of (S : String; From : Positive; To : Natural) return Tag_Name
   with Pre => From in S'Range and then To <= S'Last
   is
      function Named (Word : String) return Boolean is (Is_Word (S, From, To, Word))
      with Pre => Word'Length <= 16 and then From in S'Range and then To <= S'Last;
   begin
      return
        (if Named ("table") then Table
         elsif Named ("thead") then Head
         elsif Named ("tbody") then Rows
         elsif Named ("tr") then Row
         elsif Named ("th") then Header_Cell
         elsif Named ("td") then Cell
         elsif Named ("em") or else Named ("i") then Emphasis
         elsif Named ("strong") or else Named ("b") then Strong
         elsif Named ("code") then Code
         elsif Named ("mark") then Mark
         elsif Named ("u") then Underline
         elsif Named ("ins") then Inserted
         elsif Named ("s") then Struck
         elsif Named ("del") then Deleted
         elsif Named ("sub") then Subscript
         elsif Named ("sup") then Superscript
         elsif Named ("br") then Break
         elsif Named ("a") then Anchor
         elsif Named ("input") then Checkbox
         elsif Named ("audio") then Audio
         elsif Named ("video") then Video
         elsif Named ("source") then Media_Source
         else None);
   end Name_Of;

   procedure Read_Tag (S : String; I : Positive; Last : Natural; T : out Tag) is
      J          : Positive;
      Name_First : Positive;
      Closing    : Boolean := False;
      Name       : Tag_Name;
      Has_Href, Has_Type, Is_Checkbox, Checked : Boolean := False;
      Href_First : Positive := 1;
      Href_Last  : Natural := 0;
      Spaced_After : Boolean := False;   --  spaces were read after an attribute with no value

      procedure Refuse with Post => T.Name = None and then T.Last = 0 is
      begin
         T := (others => <>);
      end Refuse;
   begin
      T := (others => <>);
      if S (I) /= '<' or else I >= Last then
         return;
      end if;
      J := I + 1;
      if S (J) = '/' then
         Closing := True;
         if J >= Last then
            return;
         end if;
         J := J + 1;
      end if;
      Name_First := J;
      while J <= Last and then (Is_Letter (S (J)) or else S (J) in '0' .. '9') loop
         pragma Loop_Invariant (J in Name_First .. Last);
         J := J + 1;
      end loop;
      if J = Name_First or else J > Last then
         return;
      end if;
      Name := Name_Of (S, Name_First, J - 1);
      if Name = None then
         return;
      end if;

      if Closing then
         if Name in Break | Checkbox | Media_Source then
            return;
         end if;
         while J <= Last and then Is_Space (S (J)) loop
            pragma Loop_Invariant (J in Name_First + 1 .. Last);
            J := J + 1;
         end loop;
         if J <= Last and then S (J) = '>' then
            T := (Name => Name, Closing => True, Last => J, others => <>);
         end if;
         return;
      end if;

      --  An open tag: its attributes, each after a space.
      loop
         pragma Loop_Invariant (J in Name_First + 1 .. Last);
         pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
         declare
            Spaced : constant Boolean := Is_Space (S (J)) or else Spaced_After;
         begin
            while J <= Last and then Is_Space (S (J)) loop
               pragma Loop_Invariant (J in Name_First + 1 .. Last);
               pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
               J := J + 1;
            end loop;
            if J > Last then
               Refuse;
               return;
            end if;
            if S (J) = '>' or else (S (J) = '/' and then J < Last and then S (J + 1) = '>') then
               if S (J) = '/' then
                  if Name not in Break | Checkbox | Media_Source then
                     Refuse;
                     return;
                  end if;
                  J := J + 1;
               end if;
               --  The attributes each tag needs.
               if (Name = Anchor and then not Has_Href) or else (Name = Checkbox and then not Is_Checkbox)
                 or else (Name = Media_Source and then not Has_Href)
               then
                  Refuse;
                  return;
               end if;
               T := (Name => Name, Closing => False, Last => J,
                     Href_First => (if Has_Href then Href_First else 1),
                     Href_Last  => (if Has_Href then Href_Last else 0),
                     Checked => Checked);
               return;
            end if;
            if not Spaced or else not Is_Letter (S (J)) then
               Refuse;
               return;
            end if;
         end;

         --  An attribute's name, then maybe "=" and a value.
         declare
            Attr_First : constant Positive := J;
            Attr_Last  : Natural;
            Value_First : Positive := 1;
            Value_Last  : Natural := 0;
            Has_Value   : Boolean := False;

            --  After the "=": the value, quoted ("..." or '...') or bare, into
            --  Value_First .. Value_Last, J past it. Ok is False for a value
            --  that never ends or is empty.
            procedure Read_Value (Ok : out Boolean)
            with Pre  => I in S'Range and then Last <= S'Last and then S'Last < Positive'Last   --  for the prover
                         and then Attr_First > I and then J > Attr_First and then J <= Last and then S (J) = '='
                         and then (if Href_Last >= Href_First then Href_First > I and then Href_Last < J),
                 Post => (if Ok then J > Attr_First and then J <= Last and then Value_First > I
                                     and then Value_Last < J
                                     and then (if Href_Last >= Href_First
                                               then Href_First > I and then Href_Last < J))
            is
            begin
               Ok := True;
               J := J + 1;
               while J <= Last and then Is_Space (S (J)) loop
                  pragma Loop_Invariant (J in Attr_First + 1 .. Last);
                  pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
                  J := J + 1;
               end loop;
               if J > Last then
                  Ok := False;
                  return;
               end if;
               if S (J) in '"' | ''' then
                  declare
                     Quote : constant Character := S (J);
                  begin
                     J := J + 1;
                     Value_First := J;
                     while J <= Last and then S (J) /= Quote loop
                        pragma Loop_Invariant (J in Value_First .. Last);
                        pragma Loop_Invariant
                          (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
                        J := J + 1;
                     end loop;
                     if J > Last then
                        Ok := False;
                        return;
                     end if;
                     Value_Last := J - 1;
                     if J >= Last then
                        Ok := False;
                        return;
                     end if;
                     J := J + 1;   --  past the quote
                  end;
               else
                  Value_First := J;
                  while J <= Last and then not Is_Space (S (J))
                    and then S (J) not in '"' | ''' | '=' | '<' | '>' | '`'
                  loop
                     pragma Loop_Invariant (J in Value_First .. Last);
                     pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
                     J := J + 1;
                  end loop;
                  if J = Value_First or else J > Last then
                     Ok := False;
                     return;
                  end if;
                  Value_Last := J - 1;
               end if;
            end Read_Value;

         begin
            while J <= Last and then (Is_Letter (S (J)) or else S (J) in '0' .. '9' | '-') loop
               pragma Loop_Invariant (J in Attr_First .. Last);
               pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
               J := J + 1;
            end loop;
            Attr_Last := J - 1;
            Spaced_After := J <= Last and then Is_Space (S (J));
            while J <= Last and then Is_Space (S (J)) loop
               pragma Loop_Invariant (J in Attr_First + 1 .. Last);
               pragma Loop_Invariant (if Href_Last >= Href_First then Href_First > I and then Href_Last < J);
               J := J + 1;
            end loop;
            if J > Last then
               Refuse;
               return;
            end if;
            if S (J) = '=' then
               Spaced_After := False;
               Has_Value := True;
               declare
                  Ok : Boolean;
               begin
                  Read_Value (Ok);
                  if not Ok then
                     Refuse;
                     return;
                  end if;
               end;
            end if;

            --  Only these attributes, each once.
            if Name = Anchor and then Is_Word (S, Attr_First, Attr_Last, "href") and then Has_Value
              and then not Has_Href
            then
               Has_Href := True;
               Href_First := Value_First;
               Href_Last := Value_Last;
            elsif Name = Checkbox and then Is_Word (S, Attr_First, Attr_Last, "type") and then Has_Value
              and then not Has_Type
            then
               Has_Type := True;
               Is_Checkbox := Value_First in S'Range and then Is_Word (S, Value_First, Value_Last, "checkbox");
            elsif Name = Checkbox and then Is_Word (S, Attr_First, Attr_Last, "checked") then
               Checked := True;
            elsif Name = Checkbox and then Is_Word (S, Attr_First, Attr_Last, "disabled") then
               null;
            elsif Name in Audio | Video | Media_Source and then Is_Word (S, Attr_First, Attr_Last, "src")
              and then Has_Value and then not Has_Href
            then
               Has_Href := True;   --  the address, kept where an anchor's is
               Href_First := Value_First;
               Href_Last := Value_Last;
            elsif Name = Media_Source and then Is_Word (S, Attr_First, Attr_Last, "type") and then Has_Value
              and then not Has_Type
            then
               Has_Type := True;
            elsif Name in Audio | Video
              and then (Is_Word (S, Attr_First, Attr_Last, "controls")
                        or else Is_Word (S, Attr_First, Attr_Last, "loop")
                        or else Is_Word (S, Attr_First, Attr_Last, "muted")
                        or else Is_Word (S, Attr_First, Attr_Last, "autoplay")
                        or else (Has_Value and then (Is_Word (S, Attr_First, Attr_Last, "preload")
                                                     or else Is_Word (S, Attr_First, Attr_Last, "title"))))
            then
               null;
            elsif Name = Video and then Has_Value
              and then (Is_Word (S, Attr_First, Attr_Last, "poster")
                        or else Is_Word (S, Attr_First, Attr_Last, "width")
                        or else Is_Word (S, Attr_First, Attr_Last, "height"))
            then
               null;
            else
               Refuse;
               return;
            end if;
         end;
      end loop;
   end Read_Tag;

   procedure Read_Table
     (S : String; First : Positive; Last : Natural; Cells : out Cell_Array; Count : out Natural; Ok : out Boolean)
   is
      J      : Positive := First;
      T      : Tag;
      R, C   : Natural := 0;
      In_Row : Boolean := False;

      procedure Skip_Space
      with Pre  => J >= First and then First >= S'First and then Last <= S'Last and then S'Last < Positive'Last,
           Post => J >= J'Old
      is
      begin
         while J <= Last and then Is_Space (S (J)) loop
            pragma Loop_Invariant (J >= J'Loop_Entry and then J <= Last);
            J := J + 1;
         end loop;
      end Skip_Space;

      procedure Fail with Post => not Ok and then Count <= Cells'Length is
      begin
         Ok := False;
         if Count > Cells'Length then
            Count := 0;
         end if;
      end Fail;
   begin
      Cells := [others => (others => <>)];
      Count := 0;
      Ok := False;
      Skip_Space;
      if J > Last or else S (J) /= '<' then
         return;
      end if;
      Read_Tag (S, J, Last, T);
      if T.Name /= Table or else T.Closing then
         return;
      end if;
      J := T.Last + 1;

      loop
         pragma Loop_Invariant (Count <= Cells'Length and then R <= J and then J > First);
         pragma Loop_Invariant
           (for all K in 1 .. Count =>
              Cells (K).First >= First and then Cells (K).Last <= Last
              and then Cells (K).Last >= Cells (K).First - 1);
         Skip_Space;
         if J > Last or else S (J) /= '<' then
            Fail;
            return;
         end if;
         Read_Tag (S, J, Last, T);
         case T.Name is
            when Table =>
               if not T.Closing or else In_Row then
                  Fail;
                  return;
               end if;
               if T.Last < Last then
                  J := T.Last + 1;
                  Skip_Space;
                  if J <= Last then
                     Fail;   --  something after the table
                     return;
                  end if;
               end if;
               Ok := Count >= 1;
               return;
            when Head | Rows =>
               if In_Row then
                  Fail;
                  return;
               end if;
            when Row =>
               if T.Closing then
                  if not In_Row or else C = 0 then
                     Fail;
                     return;
                  end if;
                  In_Row := False;
               else
                  if In_Row then
                     Fail;
                     return;
                  end if;
                  In_Row := True;
                  R := R + 1;
                  C := 0;
               end if;
            when Header_Cell | Cell =>
               if T.Closing or else not In_Row or else Count >= Cells'Length or else C >= J then
                  Fail;
                  return;
               end if;
               C := C + 1;
               --  What the cell holds, up to its closing tag.
               declare
                  Kind    : constant Tag_Name := T.Name;
                  From    : constant Positive := T.Last + 1;
                  K       : Positive := From;
                  Inner   : Tag;
                  Closed  : Boolean := False;
               begin
                  if T.Last >= Last then
                     Fail;
                     return;
                  end if;
                  while K <= Last loop
                     pragma Loop_Invariant (K in From .. Last and then not Closed);
                     if S (K) = '<' then
                        Read_Tag (S, K, Last, Inner);
                        if Inner.Name in Structure then
                           if Inner.Name /= Kind or else not Inner.Closing then
                              Fail;
                              return;
                           end if;
                           Count := Count + 1;
                           Cells (Count) := (Row => Natural'Max (1, R), Column => C, Header => Kind = Header_Cell,
                                             First => From, Last => K - 1);
                           Closed := True;
                           J := Inner.Last;
                           exit;
                        elsif Inner.Name /= None then
                           K := Inner.Last;
                        end if;
                     end if;
                     exit when K >= Last;
                     K := K + 1;
                  end loop;
                  if not Closed then
                     Fail;
                     return;
                  end if;
               end;
            when others =>
               Fail;
               return;
         end case;
         if T.Name not in Header_Cell | Cell then
            J := T.Last;
         end if;
         if J >= Last then
            Fail;
            return;
         end if;
         J := J + 1;
      end loop;
   end Read_Table;

end Libellus.Markup;
