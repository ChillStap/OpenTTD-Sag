class TrackAccess extends GSController {
	A = -1;
	B = -1;
	C = -1;
	D = -1;
	veh = -1;
	x0 = 4;
	y0 = -1;
	st_tile = 0;
	wp_tile = 0;

	function Log(text) { print("TA: " + text); }

	function Companies() {
		local result = [];
		for (local i = 0; i < 15; i++) {
			if (GSCompany.ResolveCompanyID(i) != GSCompany.COMPANY_INVALID) result.append(i);
		}
		return result;
	}

	function WaitFor(cond, max_ticks) {
		local waited = 0;
		while (waited < max_ticks) {
			if (cond()) return true;
			GSController.Sleep(2);
			waited += 2;
		}
		return false;
	}

	function SetAccess(owner, renter, allow) {
		local result = false;
		{
			local mode = GSCompanyMode(owner);
			result = GSCompany.SetTrackAccess(renter, allow);
		}
		return result;
	}

	function FundCompanies() {
		GSCompany.ChangeBankBalance(this.A, 500000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
		GSCompany.ChangeBankBalance(this.B, 500000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
		GSCompany.ChangeBankBalance(this.C, 500000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
	}

	function AtStation() {
		local tile = GSVehicle.GetLocation(this.veh);
		return GSVehicle.GetState(this.veh) == GSVehicle.VS_AT_STATION && tile >= this.st_tile && tile < this.st_tile + 3;
	}

	function Start() {
		if (GSGame.IsMultiplayer()) {
			this.NetworkServerTest();
			return;
		}

		local list = this.Companies();
		if (list.len() != 4) {
			this.Log("need 4 companies");
			return;
		}
		this.A = list[0];
		this.B = list[1];
		this.C = list[2];
		this.D = list[3];

		this.FundCompanies();

		if (this.BuildLine()) {
			this.TrainTest();
			this.BuyoutTest();
			this.BankruptTest();
		}
		this.Log("done");
	}

	function IsClear(tile) {
		if (GSTile.IsWaterTile(tile)) return false;
		if (GSTile.IsHouseTile(tile) || GSTile.IsStationTile(tile)) return false;
		if (GSTile.IsFarmTile(tile) || GSTile.IsRockTile(tile) || GSTile.IsRoughTile(tile)) return false;
		if (GSTile.HasTreeOnTile(tile)) return false;
		if (GSTile.HasTransportType(tile, GSTile.TRANSPORT_RAIL)) return false;
		if (GSTile.HasTransportType(tile, GSTile.TRANSPORT_ROAD)) return false;
		return true;
	}

	function BuildLine() {
		local len = 20;
		local sy = GSMap.GetMapSizeY();
		for (local y = 3; y < sy - 3; y++) {
			local ok = true;
			for (local x = this.x0; x < this.x0 + len; x++) {
				local t = GSMap.GetTileIndex(x, y);
				if (!this.IsClear(t) || GSTile.GetSlope(t) != GSTile.SLOPE_FLAT) { ok = false; break; }
			}
			if (ok) {
				/* The level crossing at dx = 8 needs clear, flat tiles on both sides of the rail row. */
				foreach (dy in [-1, 1]) {
					local t = GSMap.GetTileIndex(this.x0 + 8, y + dy);
					if (!this.IsClear(t) || GSTile.GetSlope(t) != GSTile.SLOPE_FLAT) { ok = false; break; }
				}
			}
			if (ok) { this.y0 = y; break; }
		}
		if (this.y0 == -1) {
			this.Log("build: no free row");
			return false;
		}

		local depot = GSMap.GetTileIndex(this.x0, this.y0);
		local front = GSMap.GetTileIndex(this.x0 + 1, this.y0);
		this.st_tile = GSMap.GetTileIndex(this.x0 + 3, this.y0);
		this.wp_tile = GSMap.GetTileIndex(this.x0 + 11, this.y0);
		local cross_tile = GSMap.GetTileIndex(this.x0 + 8, this.y0);
		local crossing_ok = false;
		local ok = true;

		{
			local mode = GSCompanyMode(this.C);
			GSRail.SetCurrentRailType(0);
			ok = ok && GSRail.BuildRailDepot(depot, front);
			ok = ok && GSRail.BuildRailStation(this.st_tile, GSRail.RAILTRACK_NE_SW, 1, 3, GSStation.STATION_NEW);
			foreach (dx in [1, 2, 6, 7, 15, 16, 17, 18, 19]) {
				ok = ok && GSRail.BuildRailTrack(GSMap.GetTileIndex(this.x0 + dx, this.y0), GSRail.RAILTRACK_NE_SW);
			}
		}
		{
			local mode = GSCompanyMode(this.B);
			GSRail.SetCurrentRailType(0);
			foreach (dx in [8, 9, 10, 11, 12, 13, 14]) {
				ok = ok && GSRail.BuildRailTrack(GSMap.GetTileIndex(this.x0 + dx, this.y0), GSRail.RAILTRACK_NE_SW);
			}
			ok = ok && GSRail.BuildRailWaypoint(this.wp_tile);

			/* Build a B-owned road crossing at dx = 8. The train leaves B's rail across it going west. */
			GSRoad.SetCurrentRoadType(GSRoad.ROADTYPE_ROAD);
			crossing_ok = GSRoad.BuildRoad(GSMap.GetTileIndex(this.x0 + 8, this.y0 - 1), GSMap.GetTileIndex(this.x0 + 8, this.y0 + 1)) &&
				GSTile.GetOwner(cross_tile) == this.B &&
				GSTile.HasTransportType(cross_tile, GSTile.TRANSPORT_ROAD) &&
				GSTile.HasTransportType(cross_tile, GSTile.TRANSPORT_RAIL);
			ok = ok && crossing_ok;
		}
		this.Log("build=" + ok + " crossing=" + crossing_ok);
		return ok;
	}

	function BuildTrain() {
		local result = { wagon = false, orders = false, started = false, count = 0 };
		{
			local mode = GSCompanyMode(this.C);
			local engine = -1;
			local wagon = -1;
			local bestcap = 0;
			local el = GSEngineList(GSVehicle.VT_RAIL);
			for (local i = el.Begin(); !el.IsEnd(); i = el.Next()) {
				local e = i;
				if (!GSEngine.IsBuildable(e)) continue;
				local cap = GSEngine.GetCapacity(e);
				local pow = GSEngine.GetPower(e);
				if (pow > 0 && engine == -1) engine = e;
				if (pow <= 0 && cap > bestcap) { bestcap = cap; wagon = e; }
			}
			local depot = GSMap.GetTileIndex(this.x0, this.y0);
			this.veh = GSVehicle.BuildVehicle(depot, engine);
			if (this.veh != -1) {
				local wveh = GSVehicle.BuildVehicle(depot, wagon);
				result.wagon = (wveh != -1 && GSVehicle.MoveWagon(wveh, 0, this.veh, 0));
				local o1 = GSOrder.AppendOrder(this.veh, this.st_tile, GSOrder.OF_FULL_LOAD);
				local o2 = GSOrder.AppendOrder(this.veh, this.wp_tile, GSOrder.OF_NONE);
				result.orders = o1 && o2;
				result.started = GSVehicle.StartStopVehicle(this.veh);
				result.count = GSOrder.GetOrderCount(this.veh);
			}
		}
		return result;
	}

	function TrainTest() {
		this.Log("grant B->C=" + this.SetAccess(this.B, this.C, true));

		local train = this.BuildTrain();
		if (this.veh == -1) { this.Log("train: build failed"); return; }
		this.Log("train=" + train.wagon + " orders=" + train.orders + "/" + train.count + " start=" + train.started);

		/* T1: train is loading at C's station, next order is B's waypoint, checkpoint not passed. */
		local loading = this.WaitFor(function() { return this.AtStation(); }, 6000);
		local revoke1 = this.SetAccess(this.B, this.C, false);
		this.Log("t1 loading=" + loading + " revoke=" + revoke1 + " grant=" + GSCompany.HasTrackAccess(this.B, this.C));

		/* Let the train pass B's waypoint and return to C's station. */
		{
			local mode = GSCompanyMode(this.C);
			GSOrder.SetOrderFlags(this.veh, 0, GSOrder.OF_NONE);
		}
		local passed = this.WaitFor(function() { return GSVehicle.GetLocation(this.veh) >= this.wp_tile; }, 6000);

		/* T2a: at B's waypoint the checkpoint is set and the train is still on B's track: revoke must be blocked. */
		local revoke_on_track = this.SetAccess(this.B, this.C, false);
		this.Log("t2a passed=" + passed + " revoke=" + revoke_on_track + " grant=" + GSCompany.HasTrackAccess(this.B, this.C));

		local back = this.WaitFor(function() { return this.AtStation(); }, 10000);
		local removed = false;
		{
			local mode = GSCompanyMode(this.C);
			removed = GSOrder.RemoveOrder(this.veh, 1);
		}
		this.Log("t2 passed=" + passed + " back=" + back + " remove=" + removed + " orders=" + GSOrder.GetOrderCount(this.veh));
		/* T2: train left B's track across the B-owned level crossing and is back at C's station; no order to B's waypoint. */
		local revoke2 = this.SetAccess(this.B, this.C, false);
		this.Log("t2 revoke=" + revoke2 + " grant=" + GSCompany.HasTrackAccess(this.B, this.C));

		/* T3: no orders and train in its own depot. */
		{
			local mode = GSCompanyMode(this.C);
			GSOrder.RemoveOrder(this.veh, 0);
			GSVehicle.SendVehicleToDepot(this.veh);
		}
		local in_depot = this.WaitFor(function() { return GSVehicle.IsStoppedInDepot(this.veh); }, 6000);
		local revoke3 = this.SetAccess(this.B, this.C, false);
		this.Log("t3 in_depot=" + in_depot + " revoke=" + revoke3 + " grant=" + GSCompany.HasTrackAccess(this.B, this.C));
	}

	function LogNetState() {
		local companies = this.Companies();
		foreach (owner in companies) {
			foreach (renter in companies) {
				print("TRACK_ACCESS: grant " + owner + " -> " + renter + " = " + (GSCompany.HasTrackAccess(owner, renter) ? 1 : 0));
			}
		}
		local owner = -1;
		local depot = false;
		local loc = -1;
		local orders = -1;
		if (GSVehicle.IsValidVehicle(this.veh)) {
			owner = GSVehicle.GetOwner(this.veh);
			loc = GSVehicle.GetLocation(this.veh);
			depot = GSVehicle.IsStoppedInDepot(this.veh);
			if (owner >= 0) {
				{
					local mode = GSCompanyMode(owner);
					orders = GSOrder.GetOrderCount(this.veh);
				}
			}
		}
		print("TRACK_ACCESS_VEHICLE: owner=" + owner + " depot=" + (depot ? 1 : 0) + " loc=" + loc + " orders=" + orders);
	}

	function NetworkServerTest() {
		/* The network fixture starts paused with a bankruptcy buyout pending. */
		local prepared_fixture = GSGame.IsPaused();
		if (prepared_fixture) GSGame.Unpause();

		/* Wait for two real clients to join before the scenario starts. */
		if (!this.WaitFor(function() {
			local active = 0;
			local list = GSClientList();
			for (local id = list.Begin(); !list.IsEnd(); id = list.Next()) {
				if (id >= GSClient.CLIENT_FIRST && GSClient.IsActive(id)) active++;
			}
			return active >= 2;
		}, prepared_fixture ? 3000 : 600)) {
			this.Log("NET: client join timeout");
			return;
		}

		local list = this.Companies();
		if (list.len() != 4) {
			this.Log("NET: need 4 companies");
			return;
		}
		this.A = list[0];
		this.B = list[1];
		this.C = list[2];
		this.D = list[3];

		local grant_a = this.SetAccess(this.B, this.A, true);
		local revoke_a = this.SetAccess(this.B, this.A, false);
		local grant_c = this.SetAccess(this.B, this.C, true);
		this.FundCompanies();
		this.Log("NET: server setup grant_a=" + grant_a + " revoke_a=" + revoke_a + " grant_c=" + grant_c);
		if (!this.BuildLine()) {
			this.Log("NET: server build=false");
			return;
		}

		local train = this.BuildTrain();
		local built = train.wagon && train.orders && train.started;
		local moved = built && this.WaitFor(function() { return GSVehicle.GetLocation(this.veh) != GSMap.GetTileIndex(this.x0, this.y0); }, 300);
		this.Log("NET: server train built=" + built + " moved=" + moved + " loc=" + GSVehicle.GetLocation(this.veh));

		this.BankruptTest();

		GSGame.Pause();
		this.LogNetState();
		this.Log("NET: ready");
		/* Hold the paused final state until the test driver stops the server. */
		GSController.Sleep(300);
	}

	function BankruptTest() {
		local g1 = this.SetAccess(this.C, this.D, true);
		local g2 = this.SetAccess(this.D, this.C, true);
		local g3 = this.SetAccess(this.C, this.A, true);
		this.Log("bankrupt pre=" + (g1 && g2 && g3) +
			" A->D=" + GSCompany.HasTrackAccess(this.A, this.D) +
			" C->D=" + GSCompany.HasTrackAccess(this.C, this.D) +
			" D->C=" + GSCompany.HasTrackAccess(this.D, this.C) +
			" C->A=" + GSCompany.HasTrackAccess(this.C, this.A));

		GSCompany.ChangeBankBalance(this.C, -GSCompany.GetBankBalance(this.C) - 10000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);

		/* Poll until bankruptcy offers C to A, then use the non-hostile buyout path. */
		local bought = false;
		local waited = 0;
		while (waited < 24000 && !bought) {
			{
				local mode = GSCompanyMode(this.A);
				bought = GSCompany.BuyCompany(this.C, false);
			}
			if (!bought) {
				GSController.Sleep(10);
				waited += 10;
			}
		}
		local c_gone = (GSCompany.ResolveCompanyID(this.C) == GSCompany.COMPANY_INVALID);
		this.Log("bankrupt post ok=" + bought + " gone=" + c_gone +
			" A->D=" + GSCompany.HasTrackAccess(this.A, this.D) +
			" A->A=" + GSCompany.HasTrackAccess(this.A, this.A) +
			" D->A=" + GSCompany.HasTrackAccess(this.D, this.A) +
			" D->C=" + GSCompany.HasTrackAccess(this.D, this.C) +
			" C->D=" + GSCompany.HasTrackAccess(this.C, this.D) +
			" C->A=" + GSCompany.HasTrackAccess(this.C, this.A));
	}

	function BuyoutTest() {
		local g1 = this.SetAccess(this.B, this.C, true);
		local g2 = this.SetAccess(this.C, this.B, true);
		local g3 = this.SetAccess(this.B, this.A, true);
		this.Log("buy pre=" + (g1 && g2 && g3) + " B->C=" + GSCompany.HasTrackAccess(this.B, this.C) + " C->B=" + GSCompany.HasTrackAccess(this.C, this.B) + " B->A=" + GSCompany.HasTrackAccess(this.B, this.A));

		local bought = false;
		{
			local mode = GSCompanyMode(this.A);
			bought = GSCompany.BuyCompany(this.B, true);
		}
		local b_gone = (GSCompany.ResolveCompanyID(this.B) == GSCompany.COMPANY_INVALID);
		this.Log("buy post ok=" + bought + " gone=" + b_gone +
			" A->C=" + GSCompany.HasTrackAccess(this.A, this.C) +
			" A->A=" + GSCompany.HasTrackAccess(this.A, this.A) +
			" C->A=" + GSCompany.HasTrackAccess(this.C, this.A) +
			" C->B=" + GSCompany.HasTrackAccess(this.C, this.B) +
			" B->C=" + GSCompany.HasTrackAccess(this.B, this.C) +
			" B->A=" + GSCompany.HasTrackAccess(this.B, this.A));
	}
}
