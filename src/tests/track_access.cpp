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
	Company *owner = nullptr;
	Company *renter = nullptr;

	~TrackAccessTestCleanup()
	{
		_vehicle_pool.CleanPool();
		ResetVehicleHash();
		delete this->renter;
		delete this->owner;
		_railtypes[RAILTYPE_RAIL].compatible_railtypes = this->old_compatible_railtypes;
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
