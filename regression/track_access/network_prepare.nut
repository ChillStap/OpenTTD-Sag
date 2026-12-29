class TrackAccess extends GSController {
	function Start() {
		local companies = 0;
		for (local i = 0; i < 15; i++) {
			if (GSCompany.ResolveCompanyID(i) != GSCompany.COMPANY_INVALID) companies++;
		}
		if (companies != 4) {
			print("TA: NET prep: need 4 companies");
			return;
		}

		GSCompany.ChangeBankBalance(2, -GSCompany.GetBankBalance(2) - 10000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);

		local d = GSDate.GetCurrentDate();
		local last_month = GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
		for (local i = 0; i < 7; i++) {
			local month;
			do {
				GSController.Sleep(1);
				d = GSDate.GetCurrentDate();
				month = GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
			} while (month == last_month);
			last_month = month;
		}

		GSGame.Pause();
		GSController.Sleep(100000);
	}
}
