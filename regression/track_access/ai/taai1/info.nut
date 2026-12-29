class TAAI extends AIInfo {
	function GetAuthor() { return "OpenTTD Developers Team"; }
	function GetName() { return "taai1"; }
	function GetShortName() { return "TAA1"; }
	function GetDescription() { return "Idle regression test AI"; }
	function GetVersion() { return 1; }
	function GetAPIVersion() { return "17"; }
	function GetDate() { return "2026-12-29"; }
	function CreateInstance() { return "TAAI"; }
	function UseAsRandomAI() { return false; }
}
RegisterAI(TAAI());
