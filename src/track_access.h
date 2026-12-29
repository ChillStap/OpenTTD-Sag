/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0>.
 */

/** @file track_access.h Pure logic for track access revoke checks and buyout grant transfer. */

#ifndef TRACK_ACCESS_H
#define TRACK_ACCESS_H

#include "company_type.h"
#include <algorithm>
#include <array>
#include <span>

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

/** The parts of a renter train that decide if it may still enter the owner's track. */
struct TrackAccessTrainState {
	bool passed_checkpoint = false; ///< The train passed the owner's checkpoint.
	bool has_order_to_owner_rail_waypoint = false; ///< The current or an upcoming order goes to a rail waypoint of the owner.
};

/**
 * Check if a renter train may still enter the owner's track after a revoke.
 * @param state The relevant state of the train.
 * @return \c true if the train passed the checkpoint or still has a current or upcoming order to the owner's rail waypoint.
 */
inline bool TrackAccessTrainMayStillEnterOwnerTrack(const TrackAccessTrainState &state)
{
	return state.passed_checkpoint || state.has_order_to_owner_rail_waypoint;
}

/**
 * Check if any renter train may still enter the owner's track after a revoke.
 * @param trains The relevant state of all front trains of the renter.
 * @return \c true if at least one train may still enter the owner's track.
 */
inline bool CompanyMayStillEnterOwnerTrack(std::span<const TrackAccessTrainState> trains)
{
	return std::ranges::any_of(trains, TrackAccessTrainMayStillEnterOwnerTrack);
}

/**
 * Check if revoking a track access grant must be refused.
 * @param has_access The renter currently has access.
 * @param train_on_track A renter train is on an owner rail tile.
 * @param has_reservation A renter reservation reaches an owner rail tile.
 * @param may_still_enter A renter train passed the owner's checkpoint or has a current or upcoming order to the owner's rail waypoint.
 * @return \c true if the revoke must be refused.
 */
inline bool TrackAccessRevokeBlocked(bool has_access, bool train_on_track, bool has_reservation, bool may_still_enter)
{
	return has_access && (train_on_track || has_reservation || may_still_enter);
}

#endif /* TRACK_ACCESS_H */
