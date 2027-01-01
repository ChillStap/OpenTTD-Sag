class TrackAccess extends GSController {
	function Log(text) { print("CS: " + text); }

	function MonthKey() {
		local d = GSDate.GetCurrentDate();
		return GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
	}

	function WaitShareCount(company, owner, count) {
		while (GSCompany.GetShareCount(company, owner) < count) {
			GSController.Sleep(1);
		}
	}

	function Start() {
		if (!GSGame.IsMultiplayer()) {
			while (true) GSController.Sleep(100000);
		}

		this.Log("president=" + GSCompany.GetPresidentName(1));
		this.Log("ready");

		/* Wait for the client to join and buy one share in company 2.
		 * The near-control news is created after the client joins so it receives the news. */
		this.WaitShareCount(2, 3, 1);
		{
			local mode = GSCompanyMode(3);
			local first = GSCompany.BuyShares(1, 25);
			local second = GSCompany.BuyShares(1, 21);
			this.Log("setup=" + first + "," + second + " owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));
		}

		/* The client buys a second share in company 2 to signal that the first buy dialog is open. */
		this.WaitShareCount(2, 3, 2);
		GSCompany.ChangeBankBalance(1, 1000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
		this.Log("price_changed owned=" + GSCompany.GetShareCount(1, 3));

		/* Wait for the client to confirm the purchase at the new price. */
		this.WaitShareCount(1, 3, 51);
		this.Log("bought=true owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));

		/* The client buys a third share in company 2 to signal that the next buy dialog is open. */
		this.WaitShareCount(2, 3, 3);
		{
			GSCompany.ChangeBankBalance(0, 500000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
			local mode = GSCompanyMode(0);
			local ok = GSCompany.BuyShares(1, 22);
			this.Log("count_changed=" + ok + " owned=" + GSCompany.GetShareCount(1, 3) + " other=" + GSCompany.GetShareCount(1, 0) + " unowned=" + GSCompany.GetUnownedShareCount(1));
		}

		/* Wait for the client to confirm the purchase with the reduced share count. */
		this.WaitShareCount(1, 3, 53);
		this.Log("bought_more=true owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));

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
				local owned = GSCompany.GetShareCount(1, 3);
				local ok = owned > 0 ? GSCompany.SellShares(1, 75) : true;
				this.Log("revoked=" + ok + " owned=" + GSCompany.GetShareCount(1, 3) + " controller=" + GSCompany.GetControllingCompany(1));
			}
		}

		GSController.Sleep(100000);
	}
}
