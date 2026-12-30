/* The reused fixtures refer to the TrackAccess GameScript slot, so keep this name. */
class TrackAccess extends GSInfo {
	function GetAuthor()      { return "OpenTTD Developers Team"; }
	function GetName()        { return "TrackAccess"; }
	function GetShortName()   { return "TRAC"; }
	function GetDescription() { return "This runs regression-tests for company shares."; }
	function GetVersion()     { return 1; }
	function GetAPIVersion()  { return "17"; }
	function GetDate()        { return "2026-12-30"; }
	function CreateInstance() { return "TrackAccess"; }
}
RegisterGS(TrackAccess());
