--  Pictures for the page: a PNG, JPEG, TIFF (its first page), GIF or WebP
--  file read by Pictura and scaled down, never up, to a column's width. An
--  animation (GIF, WebP, APNG) plays: each frame scaled once, the one drawn
--  chosen by the clock, each shown for its own delay, as often as the file
--  says (or for ever). Past Max_Animation bytes of scaled frames, only
--  the frames read until then are played.
--
--  A file on this machine is read, named relative to the document's
--  folder. A picture on the web (https: only) is fetched only once the
--  reader has allowed it (Allow_Web), which is off for every new document:
--  fetching tells the picture's site the reader's address and when the
--  document is read. Any other address (http:, file:, data: ...) is never
--  read, and the page shows the picture's description instead. A file is
--  read once for each width: an editor lays its page out again at every
--  key, and the decoded picture is kept.
with Tabula.Canvases;

package Lector.Pictures is

   Max_File : constant := 64 * 2**20;   --  bytes: a larger file is not read
   Max_Animation : constant := 192 * 2**20;   --  bytes of scaled frames kept for one animation

   --  The picture Address names, Folder being the document's (with its
   --  final '/', or "" for the current one), at most Width pixels wide:
   --  its size, W by H, kept for Draw. Ok is False, and
   --  W and H 0, for an address that is not a file here, or a file
   --  Pictura cannot read.
   procedure Load
     (Folder, Address : String; Width : Positive; W, H : out Natural; Ok : out Boolean);

   --  Draw at X, Y the picture Load gave W pixels wide for Folder and
   --  Address; nothing if it gave none.
   procedure Draw (C : in out Tabula.Canvases.Canvas; X, Y : Integer; Folder, Address : String; W : Positive);

   --  Before the page is drawn: no animation drawn yet. After it, Wake_In
   --  says how soon one drawn shows its next frame (an hour when none).
   procedure Begin_Drawing;
   function Wake_In return Duration;

   --  Whether Address could name a file here: no scheme, no "//" host.
   function Is_Local (Address : String) return Boolean;

   ------------------------------------------------------------ the web

   --  Whether Address is a picture on the web Lector may fetch: https: only.
   function Is_Web (Address : String) return Boolean;

   --  Fetch pictures on the web, or not (the default). Load then gives
   --  Ok = False for one until it has come; it is fetched in the background
   --  (HTTPS only, redirects too; at most Max_File bytes and 30 seconds)
   --  into memory, as a browser does: never written to the disk, decoded
   --  from memory, and let go when the next document opens (Forget_Web).
   --  Nothing is sent but the request. Nuntius fetches it, over Sigillum's
   --  TLS 1.3, checked against the system's trusted roots.
   procedure Allow_Web (Yes : Boolean);
   function Web_Allowed return Boolean;

   --  How many pictures on the web Load was asked for while fetching was
   --  off, since Forget_Web: when not 0, the reader is asked.
   function Web_Asked return Natural;

   --  A new document: fetching off, nothing asked.
   procedure Forget_Web;

   --  Keep the fetching going; Busy while a picture is still coming. Arrived
   --  counts the fetches ended: when it changes, lay the page out again.
   procedure Keep_Fetching (Busy : out Boolean);
   function Arrived return Natural;

end Lector.Pictures;
