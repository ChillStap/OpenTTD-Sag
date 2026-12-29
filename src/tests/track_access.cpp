/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/gpl-2.0>.
 */

/** @file track_access.cpp Tests for track access revoke checks and buyout grant transfer. */

#include "../stdafx.h"

#include "../3rdparty/catch2/catch.hpp"

#include "../track_access.h"

#include "../safeguards.h"

TEST_CASE("TrackAccess - revoke check")
{
	constexpr CompanyID owner{1};
	constexpr CompanyID renter{2};

	SECTION("revoke is blocked while a renter train loads with the owner waypoint as next order") {
		/* Loading at the renter station: no train on the owner track, no reservation and no passed checkpoint.
		 * The next order goes to a rail waypoint of the owner. */
		const std::array<TrackAccessTrainState, 1> trains = { TrackAccessTrainState{false, true} };
		CHECK(TrackAccessTrainMayStillEnterOwnerTrack(trains[0]));
		CHECK(CompanyMayStillEnterOwnerTrack(trains));
		CHECK(TrackAccessRevokeBlocked(true, false, false, CompanyMayStillEnterOwnerTrack(trains)));
	}

	SECTION("revoke is blocked after a renter train passed the owner checkpoint, even with no waypoint order left") {
		/* Back at the renter station with no orders to the owner, but the checkpoint is still set. */
		const std::array<TrackAccessTrainState, 1> trains = { TrackAccessTrainState{true, false} };
		CHECK(TrackAccessTrainMayStillEnterOwnerTrack(trains[0]));
		CHECK(CompanyMayStillEnterOwnerTrack(trains));
		CHECK(TrackAccessRevokeBlocked(true, false, false, CompanyMayStillEnterOwnerTrack(trains)));
	}

	SECTION("revoke is blocked while a renter train is on the owner track or has a reservation there") {
		const std::array<TrackAccessTrainState, 1> trains = { TrackAccessTrainState{false, false} };
		CHECK_FALSE(CompanyMayStillEnterOwnerTrack(trains));
		CHECK(TrackAccessRevokeBlocked(true, true, false, false));
		CHECK(TrackAccessRevokeBlocked(true, false, true, false));
	}

	SECTION("revoke is allowed when the renter train is in its depot, the checkpoint is reset and no order goes to the owner") {
		const std::array<TrackAccessTrainState, 1> trains = { TrackAccessTrainState{false, false} };
		CHECK_FALSE(TrackAccessTrainMayStillEnterOwnerTrack(trains[0]));
		CHECK_FALSE(CompanyMayStillEnterOwnerTrack(trains));
		CHECK_FALSE(TrackAccessRevokeBlocked(true, false, false, CompanyMayStillEnterOwnerTrack(trains)));
	}

	SECTION("a grant that does not exist cannot be blocked") {
		CHECK_FALSE(TrackAccessRevokeBlocked(false, true, true, true));
	}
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
