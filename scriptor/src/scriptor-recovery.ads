--  What keeps unsaved work: a copy of a document's text, written a few
--  seconds after it changes, so that a crash, a power cut or a killed
--  window loses at most those seconds. The copies are kept in the state
--  folder (SCRIPTOR_STATE, else $XDG_STATE_HOME/scriptor, else
--  ~/.local/state/scriptor), under recovery/, readable by the owner only,
--  one for each document, named from its path; each begins with the path
--  it is for, so a copy is never given to another document. A copy is
--  written beside where it goes and renamed into place, so it is either
--  the old copy or the new one, never half of one.
--
--  Not in SPARK: it is files and folders. The text is checked when it is
--  read back: a copy that is not one of these is ignored, never shown.
package Scriptor.Recovery is

   --  The state folder, made when missing; "" when it cannot be.
   function State_Folder return String;

   --  Keep Text as the unsaved work of the document at Path (a full path).
   --  False when it could not be written; the work is then not lost, only
   --  not kept.
   procedure Keep (Path, Text : String; Ok : out Boolean);

   --  The copy for Path, when there is one and it is whole.
   function Has (Path : String) return Boolean;
   function Kept (Path : String) return String with Pre => Has (Path);

   --  The copy is no longer needed: saved, or the changes let go.
   procedure Forget (Path : String);

   --  Settings kept between uses, in the state folder: one "name=value"
   --  a line. "" when unset.
   function Setting (Name : String) return String;
   procedure Set_Setting (Name, Value : String);

end Scriptor.Recovery;
