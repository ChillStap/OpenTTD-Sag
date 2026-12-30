/*
 * This file is part of OpenTTD.
 * OpenTTD is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 2.
 * OpenTTD is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 * See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with OpenTTD. If not, see <https://www.gnu.org/licenses/gpl-2.0>.
 */

/** @file company_shares.cpp Tests for company shares and company control. */

#include "../stdafx.h"

#include "../3rdparty/catch2/catch.hpp"

#include "../command_type.h"
#include "../company_base.h"
#include "../company_cmd.h"
#include "../company_func.h"
#include "../economy_cmd.h"
#include "../misc_cmd.h"
#include "../network/network_base.h"
#include "../network/network_internal.h"
#include "../strings_func.h"
#include "../table/strings.h"

#include "../safeguards.h"


namespace {

constexpr CompanyID SHARE_TEST_HOME{0};
constexpr CompanyID SHARE_TEST_TARGET{1};
constexpr CompanyID SHARE_TEST_OTHER{2};

/** Restore global state and remove companies changed by a share test. */
class CompanySharesTestCleanup
{
public:
	CompanyID old_current_company = _current_company;
	CompanyID old_local_company = _local_company;
	bool old_company_shares = _settings_game.economy.company_shares;
	bool old_give_money = _settings_game.economy.give_money;
	Company *home = nullptr;
	Company *target = nullptr;
	Company *other = nullptr;

	~CompanySharesTestCleanup()
	{
		if (IsActingAsOtherCompany()) StopActingAsCompany();
		delete this->other;
		delete this->target;
		delete this->home;
		_current_company = this->old_current_company;
		_local_company = this->old_local_company;
		_settings_game.economy.company_shares = this->old_company_shares;
		_settings_game.economy.give_money = this->old_give_money;
	}
};

/** Create the home and target company used by share tests. */
void InitShareTest(CompanySharesTestCleanup &cleanup)
{
	_settings_game.economy.company_shares = true;
	cleanup.home = Company::CreateAtIndex(SHARE_TEST_HOME, StringID{}, false);
	cleanup.target = Company::CreateAtIndex(SHARE_TEST_TARGET, StringID{}, false);
	REQUIRE(cleanup.home != nullptr);
	REQUIRE(cleanup.target != nullptr);

	cleanup.home->money = 1000000;
	cleanup.target->money = 1000;
	_current_company = SHARE_TEST_HOME;
	_local_company = SHARE_TEST_HOME;
}

/** Give a company a number of unowned shares in the target. */
void OwnShares(Company *target, Owner owner, uint count)
{
	std::fill_n(target->share_owners.begin(), count, owner);
}

} // namespace

TEST_CASE("Company shares - bulk buy, cap and price")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);

	/* Company value 1000 gives a price of 10 per 1% share. */
	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == 50);
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == 5);
	CHECK(GetAmountOwnedBy(cleanup.target, INVALID_OWNER) == MAX_COMPANY_SHARES - 5);
	CHECK(cleanup.target->money == 1050); // The target company receives the payment.

	/* Buying more than available buys only the remaining shares. */
	const Money price_after_first = CalculateSharePrice(cleanup.target);
	result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, MAX_COMPANY_SHARES);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == price_after_first * (MAX_COMPANY_SHARES - 5));
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == MAX_COMPANY_SHARES);
	CHECK(cleanup.target->money == 1050 + price_after_first * (MAX_COMPANY_SHARES - 5));
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));

	/* No shares can be bought beyond the share cap. */
	result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 1);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_SHARE_LIMIT_REACHED);

	/* A company with no money still has a minimum share price of 1. */
	cleanup.target->money = 0;
	result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 1);
	CHECK(result.Failed()); // All shares are already owned.

	cleanup.target->share_owners.fill(INVALID_OWNER);
	result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 1);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == 1);
	CHECK(cleanup.target->money == 1);
}

TEST_CASE("Company shares - bulk sell releases ownership and target pays")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, MAX_COMPANY_SHARES);

	/* Selling 25 of 75 shares drops ownership below the majority threshold. */
	CommandCost result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 25);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == -250);
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == MAX_COMPANY_SHARES - 25);
	CHECK(GetAmountOwnedBy(cleanup.target, INVALID_OWNER) == 25);
	CHECK_FALSE(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
	CHECK(cleanup.target->money == 750);

	/* Selling more than owned sells only the owned shares. */
	const Money price = CalculateSharePrice(cleanup.target);
	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, MAX_COMPANY_SHARES);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == -price * (MAX_COMPANY_SHARES - 25));
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == 0);
	CHECK(GetAmountOwnedBy(cleanup.target, INVALID_OWNER) == MAX_COMPANY_SHARES);
	CHECK(cleanup.target->money == 750 - price * (MAX_COMPANY_SHARES - 25));

	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 1);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_DO_NOT_OWN_SHARES);
}

TEST_CASE("Company shares - own-company errors and control threshold")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);

	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_HOME, 1);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_SHARE_BUY_OWN_COMPANY);

	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_HOME, 1);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_SHARE_SELL_OWN_COMPANY);

	/* A majority of shares (51 of 100 total) gives control. */
	CHECK(COMPANY_TOTAL_SHARES == 100);
	CHECK(MAX_COMPANY_SHARES == 75);
	CHECK(COMPANY_CONTROL_SHARES == 51);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES - 1);
	CHECK_FALSE(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
	CHECK(GetControllingCompany(SHARE_TEST_TARGET) == INVALID_OWNER);
	cleanup.target->share_owners[COMPANY_CONTROL_SHARES - 1] = SHARE_TEST_HOME;
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
	CHECK(GetControllingCompany(SHARE_TEST_TARGET) == SHARE_TEST_HOME);

	/* A company always controls itself. */
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_HOME));
	CHECK_FALSE(DoesCompanyControl(COMPANY_SPECTATOR, SHARE_TEST_TARGET));
}

TEST_CASE("Company shares - acting stops when control is lost")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);

	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));
	CHECK(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_TARGET);
	CHECK(_current_company == SHARE_TEST_TARGET);
	CHECK(GetHomeCompany() == SHARE_TEST_HOME);

	/* Losing one share drops control below the majority threshold. */
	auto share = std::ranges::find(cleanup.target->share_owners, SHARE_TEST_HOME);
	REQUIRE(share != cleanup.target->share_owners.end());
	*share = INVALID_OWNER;

	OnTick_Companies();

	CHECK_FALSE(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_HOME);
	CHECK(_current_company == SHARE_TEST_HOME);
	CHECK(GetHomeCompany() == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - acting can start during a game tick")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);

	/* Script callbacks can run while _current_company is temporarily OWNER_NONE. */
	_current_company = OWNER_NONE;
	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));
	CHECK(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_TARGET);
	CHECK(_current_company == OWNER_NONE);
	CHECK(GetHomeCompany() == SHARE_TEST_HOME);

	/* After the game tick restores the previous current company, the next tick syncs it to the local company. */
	_current_company = SHARE_TEST_HOME;
	ProcessDeferredActingChanges();
	CHECK(_current_company == SHARE_TEST_TARGET);
}

TEST_CASE("Company shares - losing control during a game tick stops acting safely")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);

	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));

	/* During a game tick, _current_company is temporarily OWNER_NONE. */
	_current_company = OWNER_NONE;
	auto share = std::ranges::find(cleanup.target->share_owners, SHARE_TEST_HOME);
	REQUIRE(share != cleanup.target->share_owners.end());
	*share = INVALID_OWNER;

	OnTick_Companies();
	CHECK(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_TARGET);
	CHECK(_current_company == OWNER_NONE);

	/* The switch happens after the tick, when the current company is restored. */
	_current_company = SHARE_TEST_TARGET;
	ProcessDeferredActingChanges();
	CHECK_FALSE(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_HOME);
	CHECK(_current_company == SHARE_TEST_HOME);
	CHECK(GetHomeCompany() == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - cleanup when target company is removed while acting")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, MAX_COMPANY_SHARES);

	/* Also have the target own a share in the home company. */
	cleanup.home->share_owners[0] = SHARE_TEST_TARGET;

	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));

	delete cleanup.target;
	cleanup.target = nullptr;

	/* The removed company's shares are released and the actor returns home. */
	CHECK(cleanup.home->share_owners[0] == INVALID_OWNER);
	OnTick_Companies();
	CHECK_FALSE(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_HOME);
	CHECK(_current_company == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - cleanup when home company is removed while acting")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, MAX_COMPANY_SHARES);

	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));

	delete cleanup.home;
	cleanup.home = nullptr;

	/* Acting is stopped and home company shares in the target become unowned. */
	OnTick_Companies();
	CHECK_FALSE(IsActingAsOtherCompany());
	CHECK(_local_company == COMPANY_SPECTATOR);
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == 0);
	CHECK(GetAmountOwnedBy(cleanup.target, INVALID_OWNER) == MAX_COMPANY_SHARES);
}

TEST_CASE("Company shares - minority owner does not block majority control")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.other = Company::CreateAtIndex(SHARE_TEST_OTHER, StringID{}, false);
	REQUIRE(cleanup.other != nullptr);

	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES - 1);
	cleanup.target->share_owners[COMPANY_CONTROL_SHARES - 1] = SHARE_TEST_OTHER;
	CHECK_FALSE(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));

	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 1);
	REQUIRE(result.Succeeded());
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == COMPANY_CONTROL_SHARES);
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_OTHER) == 1);
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
	CHECK(GetControllingCompany(SHARE_TEST_TARGET) == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - target company must afford a share buyback")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, MAX_COMPANY_SHARES);
	cleanup.target->money = 0;

	CommandCost result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_TARGET_COMPANY_CANNOT_AFFORD_SHARES);
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == MAX_COMPANY_SHARES);
	CHECK(cleanup.target->money == 0);

	cleanup.target->money = 200;
	const Money buyback = CalculateSharePrice(cleanup.target) * 5;
	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == -buyback);
	CHECK(cleanup.target->money == 200 - buyback);
}

TEST_CASE("Company shares - setting disables trading and control")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, MAX_COMPANY_SHARES);
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));

	_settings_game.economy.company_shares = false;
	CHECK_FALSE(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
	CHECK(GetControllingCompany(SHARE_TEST_TARGET) == INVALID_OWNER);

	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_COMPANY_SHARES_DISABLED);

	/* Selling also fails while trading is disabled. */
	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_COMPANY_SHARES_DISABLED);

	_settings_game.economy.company_shares = true;
	CHECK(DoesCompanyControl(SHARE_TEST_HOME, SHARE_TEST_TARGET));
}

TEST_CASE("Company shares - network command access rejects stale control without kick")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);

	CHECK(NetworkCheckCommandAccess(SHARE_TEST_HOME, SHARE_TEST_HOME, false) == CommandAccessResult::Allowed);
	CHECK(NetworkCheckCommandAccess(COMPANY_SPECTATOR, SHARE_TEST_TARGET, true) == CommandAccessResult::Allowed);
	CHECK(NetworkCheckCommandAccess(SHARE_TEST_HOME, SHARE_TEST_TARGET, false) == CommandAccessResult::Rejected);
	CHECK(NetworkCheckCommandAccess(SHARE_TEST_HOME, CompanyID::Invalid(), false) == CommandAccessResult::Kicked);

	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);
	CHECK(NetworkCheckCommandAccess(SHARE_TEST_HOME, SHARE_TEST_TARGET, false) == CommandAccessResult::Allowed);

	/* Control lost while a command is in transit: reject without kicking. */
	cleanup.target->share_owners[0] = INVALID_OWNER;
	CHECK(NetworkCheckCommandAccess(SHARE_TEST_HOME, SHARE_TEST_TARGET, false) == CommandAccessResult::Rejected);
}

TEST_CASE("Company shares - chat identity uses controlled company")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	NetworkClientInfo ci(ClientPoolID{});
	ci.client_name = "Alice";
	ci.client_playas = SHARE_TEST_HOME;

	CHECK(NetworkResolveChatSenderCompany(nullptr, SHARE_TEST_TARGET) == SHARE_TEST_TARGET);
	CHECK(NetworkResolveChatSenderCompany(&ci, SHARE_TEST_HOME) == SHARE_TEST_HOME);
	CHECK(NetworkResolveChatSenderCompany(&ci, SHARE_TEST_TARGET) == SHARE_TEST_HOME);
	CHECK(NetworkGetChatSenderName(&ci, SHARE_TEST_HOME) == "Alice");

	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);
	CHECK(NetworkResolveChatSenderCompany(&ci, SHARE_TEST_TARGET) == SHARE_TEST_TARGET);

	/* Control lost: chat falls back to the client's own company. */
	cleanup.target->share_owners[0] = INVALID_OWNER;
	CHECK(NetworkResolveChatSenderCompany(&ci, SHARE_TEST_TARGET) == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - old saves default to unowned shares")
{
	CompanyProperties properties;
	CHECK(properties.share_owners.size() == MAX_COMPANY_SHARES);
	CHECK(std::ranges::all_of(properties.share_owners, [](Owner owner) { return owner == INVALID_OWNER; }));
	CHECK(properties.share_capital == 0);

	/* New share owners survive copying and remain serialized as one byte per share. */
	const Owner marker = SHARE_TEST_HOME;
	properties.share_owners[0] = marker;
	properties.share_owners[MAX_COMPANY_SHARES - 1] = SHARE_TEST_TARGET;
	CompanyProperties copy = properties;
	CHECK(copy.share_owners[0] == marker);
	CHECK(copy.share_owners[MAX_COMPANY_SHARES - 1] == SHARE_TEST_TARGET);
}

TEST_CASE("Company shares - takeover transfers shares to the new owner")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.other = Company::CreateAtIndex(SHARE_TEST_OTHER, StringID{}, false);
	REQUIRE(cleanup.other != nullptr);

	cleanup.home->share_owners[0] = SHARE_TEST_TARGET;
	cleanup.other->share_owners[0] = SHARE_TEST_TARGET;

	/* Ownership transfer moves the target's shares to the new owner. */
	ChangeOwnershipOfCompanyItems(SHARE_TEST_TARGET, SHARE_TEST_HOME);
	CHECK(cleanup.home->share_owners[0] == SHARE_TEST_HOME);
	CHECK(cleanup.other->share_owners[0] == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - deleting a company releases its shares in other companies")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.other = Company::CreateAtIndex(SHARE_TEST_OTHER, StringID{}, false);
	REQUIRE(cleanup.other != nullptr);

	cleanup.home->share_owners[0] = SHARE_TEST_OTHER;
	cleanup.home->share_owners[1] = SHARE_TEST_TARGET;
	cleanup.home->share_owners[2] = SHARE_TEST_HOME;

	delete cleanup.target;
	cleanup.target = nullptr;

	CHECK(cleanup.home->share_owners[1] == INVALID_OWNER);
	CHECK(cleanup.home->share_owners[0] == SHARE_TEST_OTHER);
	CHECK(cleanup.home->share_owners[2] == SHARE_TEST_HOME);
}

TEST_CASE("Company shares - controller protects target from other buyers")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.other = Company::CreateAtIndex(SHARE_TEST_OTHER, StringID{}, false);
	REQUIRE(cleanup.other != nullptr);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);

	/* Another company cannot take over a company controlled through shares. */
	_current_company = SHARE_TEST_OTHER;
	_local_company = SHARE_TEST_HOME;
	CommandCost result = CmdBuyCompany(DoCommandFlags{}, SHARE_TEST_TARGET, true);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_COMPANY_CONTROLLED_BY_OTHER);

	/* The controller may take over the controlled company, even if it is not AI. */
	_current_company = SHARE_TEST_HOME;
	result = CmdBuyCompany(DoCommandFlags{}, SHARE_TEST_TARGET, true);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == CalculateHostileTakeoverValue(cleanup.target));

	/* Without control the takeover is still limited to AI companies. */
	cleanup.target->share_owners.fill(INVALID_OWNER);
	result = CmdBuyCompany(DoCommandFlags{}, SHARE_TEST_TARGET, true);
	CHECK(result.Failed());
}

TEST_CASE("Company shares - AI buys rivals, defends and sells")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.home->is_ai = true;
	cleanup.home->money = 1000000;
	cleanup.target->money = 100000;

	/* An AI company with spare cash buys shares in another company. */
	AIShareDecision decision = DecideAIShareTrade(cleanup.home);
	CHECK(decision.action == AIShareAction::Buy);
	CHECK(decision.target == SHARE_TEST_TARGET);
	CHECK(decision.count == 5);
	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, decision.target, decision.count);
	REQUIRE(result.Succeeded());
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == 5);

	/* A rival holding 10 shares in the AI triggers a buyback of unowned own shares. */
	OwnShares(cleanup.home, SHARE_TEST_TARGET, COMPANY_CONTROL_SHARES / 2);
	decision = DecideAIShareTrade(cleanup.home);
	CHECK(decision.action == AIShareAction::Buy);
	CHECK(decision.target == SHARE_TEST_HOME);
	CHECK(decision.count == 5);
	result = CmdBuyShareInCompany(DoCommandFlag::Execute, decision.target, decision.count);
	REQUIRE(result.Succeeded());
	CHECK(GetAmountOwnedBy(cleanup.home, SHARE_TEST_HOME) == 5);
	CHECK(GetAmountOwnedBy(cleanup.home, INVALID_OWNER) == MAX_COMPANY_SHARES - 5 - COMPANY_CONTROL_SHARES / 2);

	/* A controlled AI company does not trade shares. */
	OwnShares(cleanup.home, SHARE_TEST_TARGET, COMPANY_CONTROL_SHARES);
	decision = DecideAIShareTrade(cleanup.home);
	CHECK(decision.action == AIShareAction::None);

	/* An AI company in debt sells shares in a company it does not control. */
	cleanup.home->share_owners.fill(INVALID_OWNER);
	cleanup.home->money = -1;
	decision = DecideAIShareTrade(cleanup.home);
	CHECK(decision.action == AIShareAction::Sell);
	CHECK(decision.target == SHARE_TEST_TARGET);
	CHECK(decision.count == 5);
	result = CmdSellShareInCompany(DoCommandFlag::Execute, decision.target, decision.count);
	REQUIRE(result.Succeeded());
	CHECK(GetAmountOwnedBy(cleanup.target, SHARE_TEST_HOME) == 0);

	/* The setting turns AI share trading off. */
	cleanup.home->money = 1000000;
	_settings_game.economy.company_shares = false;
	decision = DecideAIShareTrade(cleanup.home);
	CHECK(decision.action == AIShareAction::None);
}

TEST_CASE("Company shares - trade commands do not use Shift estimate only")
{
	/* Shift-click trades the maximum share count. Without NoEst, OpenTTD treats Shift
	 * as estimate only and drops the command when no confirmation appears. */
	CHECK(CommandTraits<Commands::BuyShareInCompany>::flags.Test(CommandFlag::NoEst));
	CHECK(CommandTraits<Commands::SellShareInCompany>::flags.Test(CommandFlag::NoEst));
}

TEST_CASE("Company shares - buy and sell round trip does not change the price")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.target->money = 1000;
	const Money initial_price = CalculateSharePrice(cleanup.target);
	CHECK(initial_price == 10);

	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == initial_price * 5);
	CHECK(cleanup.target->money == 1000 + initial_price * 5);
	CHECK(cleanup.target->share_capital == initial_price * 5);
	CHECK(CalculateSharePrice(cleanup.target) == initial_price);

	result = CmdSellShareInCompany(DoCommandFlag::Execute, SHARE_TEST_TARGET, 5);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == -initial_price * 5);
	CHECK(cleanup.target->money == 1000);
	CHECK(cleanup.target->share_capital == 0);
	CHECK(CalculateSharePrice(cleanup.target) == initial_price);
}

TEST_CASE("Company shares - AI buyback does not change the share price")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.home->is_ai = true;
	cleanup.home->money = 1000;
	OwnShares(cleanup.home, SHARE_TEST_TARGET, COMPANY_CONTROL_SHARES / 2);
	const Money price = CalculateSharePrice(cleanup.home);
	CHECK(price == 10);

	CommandCost result = CmdBuyShareInCompany(DoCommandFlag::Execute, SHARE_TEST_HOME, 5);
	REQUIRE(result.Succeeded());
	CHECK(result.GetCost() == price * 5);
	cleanup.home->money -= result.GetCost(); // The command processor charges the current company.
	CHECK(GetAmountOwnedBy(cleanup.home, SHARE_TEST_HOME) == 5);
	CHECK(cleanup.home->share_capital == -price * 5);
	CHECK(CalculateSharePrice(cleanup.home) == price);
}

TEST_CASE("Company shares - monthly dividends pay only owned shares")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	cleanup.target->money = 1000;
	cleanup.home->money = 1000000;
	OwnShares(cleanup.target, SHARE_TEST_HOME, 5);

	const Money per_share = CalculateShareDividend(cleanup.target);
	CHECK(per_share == 1);
	CHECK(PayShareDividends(cleanup.target) == per_share * 5);
	CHECK(cleanup.target->money == 1000 - per_share * 5);
	CHECK(cleanup.home->money == 1000000 + per_share * 5);

	/* A company that cannot afford the dividend pays nothing. */
	cleanup.home->money = 1000000;
	cleanup.target->money = 2;
	CHECK(PayShareDividends(cleanup.target) == 0);
	CHECK(cleanup.target->money == 2);
	CHECK(cleanup.home->money == 1000000);

	/* The setting turns dividends off. */
	_settings_game.economy.company_shares = false;
	cleanup.target->money = 1000;
	CHECK(PayShareDividends(cleanup.target) == 0);
	CHECK(cleanup.target->money == 1000);
}

TEST_CASE("Company shares - acting cannot give money to home or take a loan")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);
	cleanup.target->money = 100000;
	cleanup.home->money = 1000000;
	_settings_game.economy.give_money = true;
	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));

	CommandCost result = CmdGiveMoney(DoCommandFlag::Execute, 1000, SHARE_TEST_HOME);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_CANNOT_GIVE_MONEY_WHILE_ACTING);
	CHECK(cleanup.home->money == 1000000);

	result = CmdIncreaseLoan(DoCommandFlag::Execute, LoanCommand::Interval, 0);
	CHECK(result.Failed());
	CHECK(result.GetErrorMessage() == STR_ERROR_CANNOT_TAKE_LOAN_WHILE_ACTING);
}

TEST_CASE("Company shares - turning the setting off stops acting")
{
	CompanySharesTestCleanup cleanup;
	InitShareTest(cleanup);
	OwnShares(cleanup.target, SHARE_TEST_HOME, COMPANY_CONTROL_SHARES);
	REQUIRE(StartActingAsCompany(SHARE_TEST_TARGET));
	CHECK(IsActingAsOtherCompany());

	_settings_game.economy.company_shares = false;
	OnTick_Companies();
	CHECK_FALSE(IsActingAsOtherCompany());
	CHECK(_local_company == SHARE_TEST_HOME);
	CHECK(_current_company == SHARE_TEST_HOME);
}
