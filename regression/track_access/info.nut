class TrackAccess extends GSInfo {
	function GetAuthor()      { return "OpenTTD Developers Team"; }
	function GetName()        { return "TrackAccess"; }
	function GetShortName()   { return "TRAC"; }
	function GetDescription() { return "This runs regression-tests for track access revoke and buyout grant transfer."; }
	function GetVersion()     { return 1; }
	function GetAPIVersion()  { return "17"; }
	function GetDate()        { return "2026-12-29"; }
	function CreateInstance() { return "TrackAccess"; }
}
RegisterGS(TrackAccess());
