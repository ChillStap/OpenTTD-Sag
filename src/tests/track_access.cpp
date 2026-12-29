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

#include "../safeguards.h"

TEST_CASE("TrackAccess - revoke message names reservation holder")
{
	Map::Allocate(64, 64);
	ResetRailTypes();

	constexpr CompanyID owner_id{0};
	constexpr CompanyID renter_id{1};
	Company *owner = Company::CreateAtIndex(owner_id, StringID{}, false);
	Company *renter = Company::CreateAtIndex(renter_id, StringID{}, false);
	REQUIRE(owner != nullptr);
	REQUIRE(renter != nullptr);
	owner->track_access.Set(renter_id);
	renter->track_access_by.Set(owner_id);
	_current_company = owner_id;
	_local_company = owner_id;

	const TileIndex owner_tile = TileXY(1, 1);
	const TileIndex holder_tile = TileXY(2, 1);
	const TileIndex rear_tile = TileXY(3, 1);
	const TrackBits rail_x{Track::X};
	MakeRailNormal(rear_tile, renter_id, rail_x, RAILTYPE_RAIL);
	MakeRailNormal(holder_tile, renter_id, rail_x, RAILTYPE_RAIL);
	MakeRailNormal(owner_tile, owner_id, rail_x, RAILTYPE_RAIL);

	/* Only the holder train and the owner tile are reserved. The rear train
	 * waits on the unreserved tile directly behind the holder train. */
	SetTrackReservation(holder_tile, rail_x);
	SetTrackReservation(owner_tile, rail_x);

	auto make_train = [&](TileIndex tile) {
		Train *t = Train::Create();
		t->owner = renter_id;
		t->subtype = 1 << GVSF_FRONT;
		t->tile = tile;
		t->track = rail_x;
		t->direction = Direction::NE;
		t->railtypes.Set(RAILTYPE_RAIL);
		t->UpdatePosition();
		return t;
	};

	REQUIRE(Vehicle::CanAllocateItem(2));
	Train *rear = make_train(rear_tile);
	Train *holder = make_train(holder_tile);
	REQUIRE(rear->index < holder->index);
	REQUIRE(GetTrainForReservation(owner_tile, Track::X) == holder);

	CommandCost result = CmdSetTrackAccess(DoCommandFlag::Execute, renter_id, false);
	CHECK(result.Failed());
	CHECK(owner->track_access.Test(renter_id));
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
