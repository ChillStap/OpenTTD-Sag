/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/gpl-2.0>.
 */

/** @file track_access.cpp Tests for track access buyout grant transfer. */

#include "../stdafx.h"

#include "../3rdparty/catch2/catch.hpp"

#include "../track_access.h"

#include "../safeguards.h"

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
