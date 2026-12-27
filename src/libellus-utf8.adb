package body Libellus.UTF8 with SPARK_Mode is

   function Byte (Ch : Character) return Natural is (Character'Pos (Ch));

   function Is_Continuation (Ch : Character) return Boolean is (Byte (Ch) in 16#80# .. 16#BF#);

   procedure Decode (S : String; I : Positive; C : out Code_Point; Length : out Positive) is
      B0   : constant Natural := Byte (S (I));
      Need : Natural;
      Low  : Natural;   --  the smallest value of this length (no overlong forms)
      V    : Natural;
   begin
      C := Replacement;
      Length := 1;
      if B0 < 16#80# then
         C := Code_Point (B0);
         return;
      elsif B0 in 16#C2# .. 16#DF# then
         Need := 1;
         V := B0 - 16#C0#;
         Low := 16#80#;
      elsif B0 in 16#E0# .. 16#EF# then
         Need := 2;
         V := B0 - 16#E0#;
         Low := 16#800#;
      elsif B0 in 16#F0# .. 16#F4# then
         Need := 3;
         V := B0 - 16#F0#;
         Low := 16#1_0000#;
      else
         return;
      end if;
      if Need > S'Last - I then
         return;
      end if;
      for K in 1 .. Need loop
         pragma Loop_Invariant (V < 2 ** (5 + 6 * (K - 1)));
         if not Is_Continuation (S (I + K)) then
            return;
         end if;
         V := V * 64 + (Byte (S (I + K)) - 16#80#);
      end loop;
      if V < Low or else V > 16#10_FFFF# or else V in 16#D800# .. 16#DFFF# then
         return;
      end if;
      C := Code_Point (V);
      Length := Need + 1;
   end Decode;

   function Previous_Start (S : String; I : Positive) return Positive is
      J : Positive := I - 1;
   begin
      --  A sequence is at most four bytes: back over at most three
      --  continuation bytes, and only to a byte that can start one.
      for Step in 1 .. 3 loop
         pragma Loop_Invariant (J in S'First .. I - 1 and then J = I - Step);
         exit when not Is_Continuation (S (J)) or else J = S'First;
         J := J - 1;
      end loop;
      if Is_Continuation (S (J)) or else Byte (S (J)) < 16#C2# then
         --  Not the start of a longer sequence: the byte just before I is
         --  a code point (or U+FFFD) of its own.
         return I - 1;
      end if;
      declare
         C : Code_Point;
         L : Positive;
         pragma Warnings (GNATprove, Off, "* is set by * but not used after the call",
                          Reason => "only the length tells where the sequence ends");
      begin
         Decode (S, J, C, L);
         return (if J + L = I then J else I - 1);
      end;
   end Previous_Start;

   procedure Encode (C : Code_Point; S : in out String; First : Positive) is
      V : constant Natural := Natural (C);
   begin
      case Encoded_Length (C) is
         when 1 =>
            S (First) := Character'Val (V);
         when 2 =>
            S (First) := Character'Val (16#C0# + V / 64);
            S (First + 1) := Character'Val (16#80# + V mod 64);
         when 3 =>
            S (First) := Character'Val (16#E0# + V / 4096);
            S (First + 1) := Character'Val (16#80# + V / 64 mod 64);
            S (First + 2) := Character'Val (16#80# + V mod 64);
         when others =>
            S (First) := Character'Val (16#F0# + V / 262_144);
            S (First + 1) := Character'Val (16#80# + V / 4096 mod 64);
            S (First + 2) := Character'Val (16#80# + V / 64 mod 64);
            S (First + 3) := Character'Val (16#80# + V mod 64);
      end case;
   end Encode;

end Libellus.UTF8;
