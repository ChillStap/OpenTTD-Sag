/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0>.
 */

/** @file track_access.h Pure logic for track access buyout grant transfer. */

#ifndef TRACK_ACCESS_H
#define TRACK_ACCESS_H

#include "company_type.h"
#include <array>

/** Track access grant masks, indexed by owner (granted_to) and by renter (granted_by). */
struct TrackAccessGrants {
	std::array<CompanyMask, MAX_COMPANIES> granted_to{}; ///< granted_to[owner]: companies allowed to use owner's track.
	std::array<CompanyMask, MAX_COMPANIES> granted_by{}; ///< granted_by[renter]: owners whose track the renter may use.
};

/**
 * Move track access grants from the old owner to the new owner on a buyout.
 * Grants the old owner gave move with its track to the new owner, except a grant
 * to the new owner itself (a company does not need access to its own track).
 * Grants the old owner received end, because the old company no longer exists.
 * @param old_owner The company that is bought out.
 * @param new_owner The company that takes over.
 * @param grants The grant masks to change.
 */
inline void TransferTrackAccessGrants(CompanyID old_owner, CompanyID new_owner, TrackAccessGrants &grants)
{
	const CompanyMask gave = grants.granted_to[old_owner.base()];
	for (CompanyID renter = CompanyID::Begin(); renter < MAX_COMPANIES; ++renter) {
		if (!gave.Test(renter)) continue;
		if (renter != new_owner) {
			grants.granted_to[new_owner.base()].Set(renter);
			grants.granted_by[renter.base()].Set(new_owner);
		}
		grants.granted_by[renter.base()].Reset(old_owner);
	}

	/* Remove every grant that involves the old company. */
	for (CompanyID company = CompanyID::Begin(); company < MAX_COMPANIES; ++company) {
		grants.granted_to[company.base()].Reset(old_owner);
		grants.granted_by[company.base()].Reset(old_owner);
	}
	grants.granted_to[old_owner.base()] = CompanyMask{};
	grants.granted_by[old_owner.base()] = CompanyMask{};
	grants.granted_to[new_owner.base()].Reset(new_owner);
}

#endif /* TRACK_ACCESS_H */
