/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/gpl-2.0>.
 */

/** @file track_access.cpp Tests for track access. */

#include "../stdafx.h"

#include "../3rdparty/catch2/catch.hpp"

#include "../track_access.h"
#include "../company_base.h"
#include "../company_cmd.h"
#include "../company_func.h"
#include "../economy_func.h"
#include "../openttd.h"
#include "../core/pool_type.hpp"
#include "../direction_type.h"
#include "../map_func.h"
#include "../pbs.h"
#include "../rail.h"
#include "../rail_map.h"
#include "../strings_func.h"
#include "../table/strings.h"
#include "../train.h"
#include "../vehicle_base.h"
#include "../vehicle_func.h"

#include "../safeguards.h"

extern RailTypeInfo _railtypes[RAILTYPE_END];

namespace {

constexpr CompanyID TRACK_ACCESS_TEST_OWNER{0};
constexpr CompanyID TRACK_ACCESS_TEST_RENTER{1};

/** Restore global state changed by the track access tests. */
class TrackAccessTestCleanup
{
public:
	CompanyID old_current_company = _current_company;
	CompanyID old_local_company = _local_company;
	RailTypes old_compatible_railtypes = _railtypes[RAILTYPE_RAIL].compatible_railtypes;
	bool old_track_access = _settings_game.economy.track_access;
	bool old_company_shares = _settings_game.economy.company_shares;
	GameMode old_game_mode = _game_mode;
	uint old_tick_index = _cur_company_tick_index;
	TimerGameEconomy::Month old_economy_month = TimerGameEconomy::month;
	int old_economy_fluct = _economy.fluct;
	uint8_t old_difficulty_economy = _settings_game.difficulty.economy;
	Company *owner = nullptr;
	Company *renter = nullptr;
	Company *other = nullptr;

	~TrackAccessTestCleanup()
	{
		_vehicle_pool.CleanPool();
		ResetVehicleHash();
		delete this->other;
		delete this->renter;
		delete this->owner;
		_railtypes[RAILTYPE_RAIL].compatible_railtypes = this->old_compatible_railtypes;
		_settings_game.economy.track_access = this->old_track_access;
		_settings_game.economy.company_shares = this->old_company_shares;
		_game_mode = this->old_game_mode;
		_cur_company_tick_index = this->old_tick_index;
		TimerGameEconomy::month = this->old_economy_month;
		_economy.fluct = this->old_economy_fluct;
		_settings_game.difficulty.economy = this->old_difficulty_economy;
		_current_company = this->old_current_company;
		_local_company = this->old_local_company;
	}
};

/** Set up the map, companies and track access for a revoke test. */
void InitTrackAccessRevokeTest(TrackAccessTestCleanup &cleanup)
{
	Map::Allocate(64, 64);
	_railtypes[RAILTYPE_RAIL].compatible_railtypes.Set(RAILTYPE_RAIL);
	cleanup.owner = Company::CreateAtIndex(TRACK_ACCESS_TEST_OWNER, StringID{}, false);
	cleanup.renter = Company::CreateAtIndex(TRACK_ACCESS_TEST_RENTER, StringID{}, false);
	REQUIRE(cleanup.owner != nullptr);
	REQUIRE(cleanup.renter != nullptr);
	cleanup.owner->track_access.Set(TRACK_ACCESS_TEST_RENTER);
	cleanup.renter->track_access_by.Set(TRACK_ACCESS_TEST_OWNER);
	_current_company = TRACK_ACCESS_TEST_OWNER;
	_local_company = TRACK_ACCESS_TEST_OWNER;
}

/** Set up companies and an empty track access state for a grant test. */
void InitTrackAccessTest(TrackAccessTestCleanup &cleanup)
{
	Map::Allocate(64, 64);
	_railtypes[RAILTYPE_RAIL].compatible_railtypes.Set(RAILTYPE_RAIL);
	cleanup.owner = Company::CreateAtIndex(TRACK_ACCESS_TEST_OWNER, StringID{}, false);
	cleanup.renter = Company::CreateAtIndex(TRACK_ACCESS_TEST_RENTER, StringID{}, false);
	cleanup.other = Company::CreateAtIndex(CompanyID{2}, StringID{}, false);
	REQUIRE(cleanup.owner != nullptr);
	REQUIRE(cleanup.renter != nullptr);
	REQUIRE(cleanup.other != nullptr);
	_settings_game.economy.track_access = true;
	_settings_game.economy.company_shares = true;
	_current_company = TRACK_ACCESS_TEST_OWNER;
	_local_company = TRACK_ACCESS_TEST_OWNER;
}

/** Create a renter front train for a track access test. */
Train *CreateTestTrain(TileIndex tile, TrackBits track, Direction direction)
{
	Train *t = Train::Create();
	t->owner = TRACK_ACCESS_TEST_RENTER;
	t->subtype = 1 << GVSF_FRONT;
	t->tile = tile;
	t->track = track;
	t->direction = direction;
	t->railtypes.Set(RAILTYPE_RAIL);
	t->UpdatePosition();
	return t;
}

} // namespace

TEST_CASE("TrackAccess - revoke message names reservation holder")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessRevokeTest(cleanup);

	const TileIndex owner_tile = TileXY(1, 1);
	const TileIndex holder_tile = TileXY(2, 1);
	const TileIndex rear_tile = TileXY(3, 1);
	const TrackBits rail_x{Track::X};
	MakeRailNormal(rear_tile, TRACK_ACCESS_TEST_RENTER, rail_x, RAILTYPE_RAIL);
	MakeRailNormal(holder_tile, TRACK_ACCESS_TEST_RENTER, rail_x, RAILTYPE_RAIL);
	MakeRailNormal(owner_tile, TRACK_ACCESS_TEST_OWNER, rail_x, RAILTYPE_RAIL);

	/* Only the holder train and the owner tile are reserved. The rear train
	 * waits on the unreserved tile directly behind the holder train. */
	SetTrackReservation(holder_tile, rail_x);
	SetTrackReservation(owner_tile, rail_x);

	REQUIRE(Vehicle::CanAllocateItem(2));
	Train *rear = CreateTestTrain(rear_tile, rail_x, Direction::NE);
	Train *holder = CreateTestTrain(holder_tile, rail_x, Direction::NE);
	REQUIRE(rear->index < holder->index);
	REQUIRE(GetTrainForReservation(owner_tile, Track::X) == holder);

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, false);
	CHECK(result.Failed());
	CHECK(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));
	CHECK(result.GetErrorVehicle() == holder->index);
	CHECK(result.GetEncodedMessage() == GetEncodedString(STR_ERROR_TRACK_ACCESS_TRAIN_RESERVATION, holder->index));
}

TEST_CASE("TrackAccess - revoke message names train leaving depot with reservation")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessRevokeTest(cleanup);

	const TileIndex owner_tile = TileXY(1, 1);
	const TileIndex depot_tile = TileXY(2, 1);
	const TrackBits rail_x{Track::X};
	MakeRailNormal(owner_tile, TRACK_ACCESS_TEST_OWNER, rail_x, RAILTYPE_RAIL);
	MakeRailDepot(depot_tile, TRACK_ACCESS_TEST_RENTER, DepotID{0}, DiagDirection::NE, RAILTYPE_RAIL);
	SetTrackReservation(owner_tile, rail_x);
	SetDepotReservation(depot_tile, true);

	REQUIRE(Vehicle::CanAllocateItem(1));
	Train *holder = CreateTestTrain(depot_tile, rail_x, Direction::NE);

	REQUIRE(IsRailDepotTile(depot_tile));
	REQUIRE(GetTrainForReservation(owner_tile, Track::X) == holder);

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, false);
	CHECK(result.Failed());
	CHECK(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));
	CHECK(result.GetErrorVehicle() == holder->index);
	CHECK(result.GetEncodedMessage() == GetEncodedString(STR_ERROR_TRACK_ACCESS_TRAIN_RESERVATION, holder->index));
}

TEST_CASE("TrackAccess - buyout grant transfer")
{
	constexpr CompanyID A{0};
	constexpr CompanyID B{1};
	constexpr CompanyID C{2};

	TrackAccessGrants grants;
	/* Before the buyout: B granted access to C and to A, C granted access to B. */
	grants.granted_to[B.base()].Set(C);
	grants.granted_to[B.base()].Set(A);
	grants.granted_by[C.base()].Set(B);
	grants.granted_by[A.base()].Set(B);
	grants.granted_to[C.base()].Set(B);
	grants.granted_by[B.base()].Set(C);

	TransferTrackAccessGrants(B, A, grants);

	SECTION("grants made by the bought company move to the buyer") {
		CHECK(grants.granted_to[A.base()].Test(C));
		CHECK(grants.granted_by[C.base()].Test(A));
		CHECK_FALSE(grants.granted_by[C.base()].Test(B));
	}

	SECTION("grants received by the bought company end") {
		CHECK_FALSE(grants.granted_to[C.base()].Test(B));
		CHECK_FALSE(grants.granted_to[C.base()].Test(A));
	}

	SECTION("no grant to the buyer itself and no bits of the bought company remain") {
		CHECK_FALSE(grants.granted_to[A.base()].Test(A));
		CHECK_FALSE(grants.granted_by[A.base()].Test(B));
		CHECK_FALSE(grants.granted_to[B.base()].Test(C));
		CHECK_FALSE(grants.granted_to[B.base()].Test(A));
		CHECK_FALSE(grants.granted_by[B.base()].Test(C));
	}
}

TEST_CASE("TrackAccess - grant and revoke updates both companies")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessTest(cleanup);

	CHECK_FALSE(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));
	CHECK_FALSE(cleanup.renter->track_access_by.Test(TRACK_ACCESS_TEST_OWNER));

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, true);
	REQUIRE(result.Succeeded());
	CHECK(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));
	CHECK(cleanup.renter->track_access_by.Test(TRACK_ACCESS_TEST_OWNER));

	/* Revoking clears the grant on both sides. */
	result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, false);
	REQUIRE(result.Succeeded());
	CHECK_FALSE(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));
	CHECK_FALSE(cleanup.renter->track_access_by.Test(TRACK_ACCESS_TEST_OWNER));

	/* A company cannot grant access to itself. */
	result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_OWNER, true);
	CHECK(result.Failed());
}

TEST_CASE("TrackAccess - disabled setting blocks grants and existing access")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessTest(cleanup);

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, true);
	REQUIRE(result.Succeeded());
	CHECK(CanCompanyUseRailTile(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));
	CHECK(RailOwnersShareSignalBlock(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));

	_settings_game.economy.track_access = false;

	/* Existing grants have no effect while the setting is off. */
	CHECK_FALSE(CanCompanyUseRailTile(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));
	CHECK(CanCompanyUseRailTile(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_OWNER));
	CHECK_FALSE(RailOwnersShareSignalBlock(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));
	CHECK(RailOwnersShareSignalBlock(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_OWNER));

	/* New grants are blocked while the setting is off. */
	result = CmdSetTrackAccess(DoCommandFlag::Execute, CompanyID{2}, true);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_TRACK_ACCESS_DISABLED);
	CHECK_FALSE(cleanup.owner->track_access.Test(CompanyID{2}));

	/* Revoking an old grant is still allowed while the setting is off. */
	result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, false);
	REQUIRE(result.Succeeded());
	CHECK_FALSE(cleanup.owner->track_access.Test(TRACK_ACCESS_TEST_RENTER));

	/* Turning the setting on makes access work again. */
	_settings_game.economy.track_access = true;
	result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, true);
	REQUIRE(result.Succeeded());
	CHECK(CanCompanyUseRailTile(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));
	CHECK(RailOwnersShareSignalBlock(TRACK_ACCESS_TEST_OWNER, TRACK_ACCESS_TEST_RENTER));
}

TEST_CASE("TrackAccess - summary lists companies, rents and disabled note")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessTest(cleanup);

	/* No grants: both sections are empty and no rent is due. */
	std::vector<CompanyTrackAccessLine> lines = GetCompanyTrackAccessSummary(cleanup.owner);
	REQUIRE(lines.size() == 6);
	CHECK(lines[0].type == CompanyTrackAccessLineType::Header);
	CHECK(lines[0].string == STR_COMPANY_TRACK_ACCESS_VIEW_ALLOWED_SECT);
	CHECK(lines[1].type == CompanyTrackAccessLineType::None);
	CHECK(lines[1].string == STR_COMPANY_TRACK_ACCESS_VIEW_NONE);
	CHECK(lines[2].type == CompanyTrackAccessLineType::Header);
	CHECK(lines[2].string == STR_COMPANY_TRACK_ACCESS_VIEW_USES_SECT);
	CHECK(lines[3].type == CompanyTrackAccessLineType::None);
	CHECK(lines[4].string == STR_COMPANY_TRACK_ACCESS_VIEW_RENT_RECEIVED);
	CHECK(lines[4].money == 0);
	CHECK(lines[5].string == STR_COMPANY_TRACK_ACCESS_VIEW_RENT_PAID);
	CHECK(lines[5].money == 0);

	/* The owner allows the renter and may use the track of the other company. */
	cleanup.owner->track_access.Set(TRACK_ACCESS_TEST_RENTER);
	cleanup.renter->track_access_by.Set(TRACK_ACCESS_TEST_OWNER);
	cleanup.owner->track_access_by.Set(CompanyID{2});
	cleanup.other->track_access.Set(TRACK_ACCESS_TEST_OWNER);
	lines = GetCompanyTrackAccessSummary(cleanup.owner);
	REQUIRE(lines.size() == 6);
	CHECK(lines[1].type == CompanyTrackAccessLineType::Company);
	CHECK(lines[1].company == TRACK_ACCESS_TEST_RENTER);
	CHECK(lines[3].type == CompanyTrackAccessLineType::Company);
	CHECK(lines[3].company == CompanyID{2});
	CHECK(lines[4].money == TRACK_ACCESS_MONTHLY_RENT);
	CHECK(lines[5].money == TRACK_ACCESS_MONTHLY_RENT);

	/* With the setting off the grants stay listed, rent is 0 and a note is shown. */
	_settings_game.economy.track_access = false;
	lines = GetCompanyTrackAccessSummary(cleanup.owner);
	REQUIRE(lines.size() == 7);
	CHECK(lines[1].company == TRACK_ACCESS_TEST_RENTER);
	CHECK(lines[3].company == CompanyID{2});
	CHECK(lines[4].money == 0);
	CHECK(lines[5].money == 0);
	CHECK(lines[6].type == CompanyTrackAccessLineType::Note);
	CHECK(lines[6].string == STR_COMPANY_TRACK_ACCESS_VIEW_DISABLED);

	/* A null company gives no lines. */
	CHECK(GetCompanyTrackAccessSummary(nullptr).empty());
}

TEST_CASE("TrackAccess - monthly economy tick pays rent only when setting is on")
{
	TrackAccessTestCleanup cleanup;
	InitTrackAccessTest(cleanup);

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, TRACK_ACCESS_TEST_RENTER, true);
	REQUIRE(result.Succeeded());
	cleanup.owner->money = 100000;
	cleanup.renter->money = 100000;
	_game_mode = GameMode::Normal;
	TimerGameEconomy::month = 1; // Skip the quarterly company statistics update.
	_settings_game.difficulty.economy = 0;
	_economy.fluct = 1; // Avoid recession news during the monthly callback.

	EconomyCompaniesMonthly();
	CHECK(cleanup.owner->money == 100000 + TRACK_ACCESS_MONTHLY_RENT);
	CHECK(cleanup.renter->money == 100000 - TRACK_ACCESS_MONTHLY_RENT);

	/* No rent is paid while the setting is off. */
	_settings_game.economy.track_access = false;
	cleanup.owner->money = 100000;
	cleanup.renter->money = 100000;
	EconomyCompaniesMonthly();
	CHECK(cleanup.owner->money == 100000);
	CHECK(cleanup.renter->money == 100000);

	/* Rent starts again when the setting is turned on. */
	_settings_game.economy.track_access = true;
	EconomyCompaniesMonthly();
	CHECK(cleanup.owner->money == 100000 + TRACK_ACCESS_MONTHLY_RENT);
	CHECK(cleanup.renter->money == 100000 - TRACK_ACCESS_MONTHLY_RENT);
}
