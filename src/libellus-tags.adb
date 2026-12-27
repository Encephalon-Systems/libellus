with Libellus.Classes; use Libellus.Classes;

package body Libellus.Tags with SPARK_Mode is

   function Lower (Ch : Character) return Character
   is (if Ch in 'A' .. 'Z' then Character'Val (Character'Pos (Ch) + 32) else Ch);

   function Starts_With (S : String; I : Positive; Last : Natural; Prefix : String) return Boolean is
   begin
      if Prefix'Length = 0 then
         return True;
      end if;
      if Last < I or else Last - I + 1 < Prefix'Length then
         return False;
      end if;
      for K in 0 .. Prefix'Length - 1 loop
         pragma Loop_Invariant (I + K <= Last);
         if Lower (S (I + K)) /= Lower (Prefix (Prefix'First + K)) then
            return False;
         end if;
      end loop;
      return True;
   end Starts_With;

   --  The spec's "whitespace" inside tags: space, tab, line endings, form feed.
   function Is_Tag_Space (Ch : Character) return Boolean
   is (Ch in ' ' | ASCII.HT | ASCII.LF | ASCII.CR | ASCII.FF | ASCII.VT);

   --  From J, past any whitespace (to at most Last + 1).
   function Skip_Space (S : String; J : Positive; Last : Natural) return Positive
   with Pre  => Last <= S'Last and then Last < Positive'Last and then J <= Last + 1 and then J >= S'First,
        Post => Skip_Space'Result in J .. Last + 1
   is
      K : Positive := J;
   begin
      while K <= Last and then Is_Tag_Space (S (K)) loop
         pragma Loop_Invariant (K in J .. Last);
         pragma Loop_Variant (Increases => K);
         K := K + 1;
      end loop;
      return K;
   end Skip_Space;

   --  A tag name from J: an ASCII letter, then letters, digits or '-'.
   --  The index just after it, or J when there is none.
   function Tag_Name (S : String; J : Positive; Last : Natural) return Positive
   with Pre  => Last <= S'Last and then Last < Positive'Last and then J <= Last + 1 and then J >= S'First,
        Post => Tag_Name'Result in J .. Last + 1
   is
      K : Positive := J;
   begin
      if J > Last or else not Is_ASCII_Letter (S (J)) then
         return J;
      end if;
      K := J + 1;
      while K <= Last and then (Is_ASCII_Alphanumeric (S (K)) or else S (K) = '-') loop
         pragma Loop_Invariant (K in J + 1 .. Last);
         pragma Loop_Variant (Increases => K);
         K := K + 1;
      end loop;
      return K;
   end Tag_Name;

   function Open_Tag (S : String; I : Positive; Last : Natural) return Natural is
      K : Positive;
   begin
      if Last = Positive'Last or else I >= Last or else S (I) /= '<' then
         return 0;
      end if;
      K := Tag_Name (S, I + 1, Last);
      if K = I + 1 then
         return 0;
      end if;
      --  Attributes: whitespace, a name, and optionally = and a value.
      loop
         pragma Loop_Invariant (K in I + 2 .. Last + 1);
         pragma Loop_Variant (Increases => K);
         declare
            After_Space : constant Positive := Skip_Space (S, K, Last);
            N           : Positive := After_Space;
         begin
            if After_Space > K and then After_Space <= Last
              and then (Is_ASCII_Letter (S (After_Space)) or else S (After_Space) in '_' | ':')
            then
               N := After_Space + 1;
               while N <= Last and then (Is_ASCII_Alphanumeric (S (N)) or else S (N) in '_' | '.' | ':' | '-') loop
                  pragma Loop_Invariant (N in After_Space + 1 .. Last);
                  pragma Loop_Variant (Increases => N);
                  N := N + 1;
               end loop;
               --  An optional value.
               declare
                  V : constant Positive := Skip_Space (S, N, Last);
               begin
                  if V <= Last and then S (V) = '=' then
                     declare
                        W : constant Positive := Skip_Space (S, V + 1, Last);
                     begin
                        if W > Last then
                           return 0;
                        elsif S (W) in ''' | '"' then
                           declare
                              Q : constant Character := S (W);
                              E : Positive := W + 1;
                           begin
                              while E <= Last and then S (E) /= Q loop
                                 pragma Loop_Invariant (E in W + 1 .. Last);
                                 pragma Loop_Variant (Increases => E);
                                 E := E + 1;
                              end loop;
                              if E > Last then
                                 return 0;
                              end if;
                              N := E + 1;
                           end;
                        else
                           --  Unquoted: no whitespace, quotes, =, <, > or `.
                           declare
                              E : Positive := W;
                           begin
                              while E <= Last
                                and then not (Is_Tag_Space (S (E)) or else S (E) in '"' | ''' | '=' | '<' | '>' | '`')
                                and then Character'Pos (S (E)) > 32
                              loop
                                 pragma Loop_Invariant (E in W .. Last);
                                 pragma Loop_Variant (Increases => E);
                                 E := E + 1;
                              end loop;
                              if E = W then
                                 return 0;
                              end if;
                              N := E;
                           end;
                        end if;
                     end;
                  end if;
               end;
               K := N;
            else
               --  No more attributes: optional whitespace, an optional '/', then '>'.
               if After_Space <= Last and then S (After_Space) = '>' then
                  return After_Space;
               elsif After_Space < Last and then S (After_Space) = '/' and then S (After_Space + 1) = '>' then
                  return After_Space + 1;
               else
                  return 0;
               end if;
            end if;
         end;
      end loop;
   end Open_Tag;

   function Closing_Tag (S : String; I : Positive; Last : Natural) return Natural is
   begin
      if Last = Positive'Last or else I >= Last or else I + 1 >= Last or else S (I) /= '<' or else S (I + 1) /= '/'
      then
         return 0;
      end if;
      declare
         K : constant Positive := Tag_Name (S, I + 2, Last);
      begin
         if K = I + 2 then
            return 0;
         end if;
         declare
            E : constant Positive := Skip_Space (S, K, Last);
         begin
            return (if E <= Last and then S (E) = '>' then E else 0);
         end;
      end;
   end Closing_Tag;

   type Name_List is array (Positive range <>) of String (1 .. 10);

   --  Condition 6's names, padded with spaces to ten characters.
   Block_Names : constant Name_List :=
     ["address   ", "article   ", "aside     ", "base      ", "basefont  ", "blockquote", "body      ",
      "caption   ", "center    ", "col       ", "colgroup  ", "dd        ", "details   ", "dialog    ",
      "dir       ", "div       ", "dl        ", "dt        ", "fieldset  ", "figcaption", "figure    ",
      "footer    ", "form      ", "frame     ", "frameset  ", "h1        ", "h2        ", "h3        ",
      "h4        ", "h5        ", "h6        ", "head      ", "header    ", "hr        ", "html      ",
      "iframe    ", "legend    ", "li        ", "link      ", "main      ", "menu      ", "menuitem  ",
      "nav       ", "noframes  ", "ol        ", "optgroup  ", "option    ", "p         ", "param     ",
      "search    ", "section   ", "summary   ", "table     ", "tbody     ", "td        ", "tfoot     ",
      "th        ", "thead     ", "title     ", "tr        ", "track     ", "ul        "];

   function Trimmed_Length (Name : String) return Natural
   with Post => Trimmed_Length'Result <= Name'Length
   is
   begin
      for K in reverse Name'Range loop
         if Name (K) /= ' ' then
            return K - Name'First + 1;
         end if;
      end loop;
      return 0;
   end Trimmed_Length;

   --  S (J .. Last) begins with Name, and Name is followed by whitespace, the
   --  end of the line, '>' or (when Slash) "/>".
   function Name_Here (S : String; J : Positive; Last : Natural; Name : String; Slash : Boolean) return Boolean
   with Pre => J in S'Range and then Last <= S'Last and then Last < Positive'Last and then Name'Length <= 64
   is
   begin
      if not Starts_With (S, J, Last, Name) then
         return False;
      end if;
      if Last < J or else Last - J + 1 <= Name'Length then
         return Last >= J - 1 and then Last - J + 1 = Name'Length;
      end if;
      declare
         A : constant Positive := J + Name'Length;
      begin
         return Is_Tag_Space (S (A)) or else S (A) = '>'
           or else (Slash and then S (A) = '/' and then A < Last and then S (A + 1) = '>');
      end;
   end Name_Here;

   function Block_Start (S : String; I : Positive; Last : Natural; Can_Seven : Boolean) return Natural is
   begin
      if Last = Positive'Last or else I >= Last or else S (I) /= '<' then
         return 0;
      end if;
      for Name of Name_List'(["script    ", "pre       ", "textarea  ", "style     "]) loop
         if Name_Here (S, I + 1, Last, Name (1 .. Trimmed_Length (Name)), Slash => False) then
            return 1;
         end if;
      end loop;
      if Starts_With (S, I, Last, "<!--") then
         return 2;
      elsif S (I + 1) = '?' then
         return 3;
      elsif I + 2 <= Last and then S (I + 1) = '!' and then Is_ASCII_Letter (S (I + 2)) then
         return 4;
      elsif Starts_With (S, I, Last, "<![CDATA[") then
         return 5;
      end if;
      declare
         J : constant Positive := (if S (I + 1) = '/' then I + 2 else I + 1);
      begin
         if J <= Last then
            for Name of Block_Names loop
               if Name_Here (S, J, Last, Name (1 .. Trimmed_Length (Name)), Slash => True) then
                  return 6;
               end if;
            end loop;
         end if;
      end;
      if Can_Seven then
         declare
            E : Natural := Open_Tag (S, I, Last);
         begin
            if E = 0 then
               E := Closing_Tag (S, I, Last);
            end if;
            if E /= 0 and then (E = Last or else Skip_Space (S, E + 1, Last) = Last + 1) then
               return 7;
            end if;
         end;
      end if;
      return 0;
   end Block_Start;

   --  Whether Needle occurs in S (I .. Last), ignoring ASCII case.
   function Contains (S : String; I : Positive; Last : Natural; Needle : String) return Boolean
   with Pre => I in S'Range and then Last <= S'Last and then Needle'Length in 1 .. 64
   is
   begin
      if Last < I or else Last - I + 1 < Needle'Length then
         return False;
      end if;
      for J in I .. Last - Needle'Length + 1 loop
         if Starts_With (S, J, Last, Needle) then
            return True;
         end if;
      end loop;
      return False;
   end Contains;

   function Block_Ends (S : String; I : Positive; Last : Natural; Kind : Natural) return Boolean is
   begin
      case Kind is
         when 1 =>
            return Contains (S, I, Last, "</script>") or else Contains (S, I, Last, "</pre>")
              or else Contains (S, I, Last, "</textarea>") or else Contains (S, I, Last, "</style>");
         when 2 =>
            return Contains (S, I, Last, "-->");
         when 3 =>
            return Contains (S, I, Last, "?>");
         when 4 =>
            return Contains (S, I, Last, ">");
         when 5 =>
            return Contains (S, I, Last, "]]>");
         when others =>
            return False;
      end case;
   end Block_Ends;

end Libellus.Tags;
