class TrackAccess extends GSController {
	function DaysInMonth(year, month) {
		local first = GSDate.GetDate(year, month, 1);
		if (month == 12) return GSDate.GetDate(year + 1, 1, 1) - first;
		return GSDate.GetDate(year, month + 1, 1) - first;
	}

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
		local last_month = GSDate.GetMonth(d);
		local last_year = GSDate.GetYear(d);
		local months = 0;
		while (months < 6) {
			GSController.Sleep(1);
			d = GSDate.GetCurrentDate();
			local month = GSDate.GetMonth(d);
			local year = GSDate.GetYear(d);
			if (month != last_month || year != last_year) {
				months++;
				last_month = month;
				last_year = year;
			}
		}

		d = GSDate.GetCurrentDate();
		local last_day = this.DaysInMonth(GSDate.GetYear(d), GSDate.GetMonth(d));
		while (GSDate.GetDayOfMonth(GSDate.GetCurrentDate()) < last_day - 4) GSController.Sleep(1);

		GSGame.Pause();
		GSController.Sleep(100000);
	}
}
