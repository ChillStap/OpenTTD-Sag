class TrackAccess extends GSController {
	function Log(text) { print("CS: " + text); }

	function MonthKey() {
		local d = GSDate.GetCurrentDate();
		return GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
	}

	function Start() {
		if (!GSGame.IsMultiplayer()) {
			while (true) GSController.Sleep(100000);
		}

		this.Log("president=" + GSCompany.GetPresidentName(1));
		{
			local mode = GSCompanyMode(3);
			local ok = GSCompany.BuyShares(1, 51);
			this.Log("bought=" + ok + " owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));
		}

		local last = this.MonthKey();
		local changes = 0;
		while (changes < 1) {
			GSController.Sleep(1);
			local month = this.MonthKey();
			if (month != last) {
				changes++;
				last = month;
				this.Log("month=" + changes);
				local mode = GSCompanyMode(3);
				local ok = GSCompany.SellShares(1, 51);
				this.Log("revoked=" + ok + " owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));
			}
		}

		GSController.Sleep(100000);
	}
}
