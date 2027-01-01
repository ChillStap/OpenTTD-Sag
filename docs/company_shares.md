# Company shares

Last updated:    2027-01-01

Company shares let companies buy and sell ownership in each other. A majority owner controls the company through shares.

## 1.0) Setting

The setting `economy.company_shares` turns company shares on or off. It is on by default and can be changed in the Settings window under Economy.

When the setting is off, companies cannot trade shares, share ownership gives no control, and acting as a controlled company stops at the next game tick. Existing share records stay in the save game but have no effect until the setting is turned on again.

## 2.0) Shares and price

- A company has 100 shares of 1% each.
- At most 75 shares (75%) are available for purchase. The rest stay outside the market.
- One company can own at most 75 shares in another company.
- One share costs 1% of the company value minus the net cash from share trades, with a minimum price of 1. Net cash from share trades is tracked separately, so share trades do not change the share price.
- Buying shares pays the target company. The buyer pays the price.
- Selling shares makes the target company pay the buyer. The sale fails if the target company cannot afford the payment.
- Shares become unowned when their owner is removed. When their owner is taken over, its shares transfer to the new owner.

### 2.1) Dividends

Each economy month, every company pays a dividend to the owners of its owned shares. The dividend per share is 1/100 of the share price, with a minimum of 1. Unowned shares and shares held by the company itself get no dividend. If the paying company cannot afford the total dividend, it pays nothing that month.

## 3.0) Control

A company controls another company when it owns at least 51 of its 100 shares (51%).

A controller can:

- Select "Perform actions as this company" in the company window and act as the controlled company.
- Take over the controlled company in single-player without the usual AI-only limit.
- Get the first offer to buy the company when it goes bankrupt.

A company controlled by another company cannot be taken over by a different company. The controller must be the buyer.

Losing majority ownership stops acting as the company at the next game tick. Removing the controller or the controlled company releases the affected shares and stops acting.

While acting as a controlled company, the controller cannot give money to its own company and cannot take a loan.

## 4.0) AI companies

AI companies trade shares once per economy month when the setting is on and AI companies are active:

- Trade up to 25 shares per month. The actual count is limited by the available cash and the cash reserve.
- Buy shares in another company until they own 51 shares of an AI company, or 50 shares of a non-AI company.
- Buy back unowned shares of themselves when another company owns at least 25 of their shares. The buyback costs company money and does not change the share price. The shares can no longer be bought by other companies.
- Sell shares when their money is below zero. They keep enough shares to stay in control and skip companies that cannot pay for the buyback.
- Do not trade shares while they are controlled by another company.

AI companies cannot gain control of a non-AI company. The trade command fails if an AI company would reach 51 shares in a non-AI company, and a majority of shares gives an AI company no control of a non-AI company.

AI trading runs only on the server in network games and only when AI companies are allowed in multiplayer.

## 5.0) Console commands

These commands are for local play and testing:

| Command | Effect |
| --- | --- |
| `buy_shares <company-id> [count]` | Buy shares in another company. `count` defaults to 5 and must be 1 to 75. |
| `sell_shares <company-id> [count]` | Sell shares in another company. `count` defaults to 5 and must be 1 to 75. |
| `dump_shares` | Print unowned shares, price, share capital, share owners, the controller, yearly share finance totals, and share news for every company. |
| `share_ui click <company-id> buy\|sell [shift\|ctrl]` | Test hook to open the company window and click a share button. Available in debug builds, and in release builds only when `OPENTTD_TEST_SHARE_UI=1` is set. |
| `share_ui dump`, `share_ui yes`, `share_ui no` | Test hooks to print or answer the active share confirmation dialog. |
| `schedule in-ticks <ticks> <script>` | Run a local console script after a number of game ticks. The network share test uses this to wait between dialog steps. |
| `act_as <company-id> [force]` | Act as a company that you control through shares. `force` skips the control check and is a local test hook. It is available in debug builds, and in release builds only when the `OPENTTD_TEST_ACT_AS_FORCE=1` environment variable is set (used by the network tests). The server still rejects commands and chat from a client that does not control the company. |
| `stop_acting` | Return to your own company. |

Company IDs are zero-based indexes, as in the other company console commands.

## 6.0) GameScript API

The following methods are available in `ScriptCompany` for both AI and GameScripts:

- `BuyShares(company, count)`: buy up to `count` shares in another company.
- `SellShares(company, count)`: sell up to `count` shares in another company.
- `GetShareCount(company, owner)`: number of shares that `owner` owns in `company`.
- `GetUnownedShareCount(company)`: number of unowned shares in `company`.
- `GetShareOwner(company, index)`: owner of share `index` (0 to 74), or `COMPANY_INVALID` for an unowned share.
- `GetControllingCompany(company)`: company that controls `company`, or `COMPANY_INVALID`.

Every method returns 0, `false`, or `COMPANY_INVALID` when a company is invalid. Buy and sell return `false` when the setting is off, a company is invalid, or the trade fails.

## 7.0) Saves and network games

Share owners are saved per company as one byte per share. The net cash from share sales and the yearly share trading and share dividend amounts are saved with the company. Saves from before the share format load with all shares unowned, no share capital and no share finance history.

Share trades use the normal command system. On a network server the server checks that a client controls the company it acts as. A chat message from a client that does not control that company is shown as from the client's own company. Share control does not depend on the client; it is stored with the company.

## 8.0) Track access

The setting `economy.track_access` turns track access on or off. It is off by default and can be changed in the Settings window under Economy. When the setting is off, companies cannot grant new access. Existing grants stay in the save game and stay listed in the track access window, but they have no effect: trains cannot use the other company's track and no rent is paid. The grants work again when the setting is turned on.

The track access window shows the grants of a company. Open it with the Track access button in the company window. It shows:

- The companies allowed on this company's track.
- The track owners this company may use.
- The monthly rent received and paid, which is the grant count times 1,000. The rent is 0 while the setting is off.
- A note when track access is turned off in the settings.

The window refreshes when access is granted or revoked, when the company is renamed, when the setting changes, after a takeover and when another company is removed.

A company grants or revokes access to its own track in the company window of the other company. A grant can only be revoked when the other company has no train or reservation on the track and no train may still enter it. Every economy month, each grant pays 1,000 from the renter to the track owner.

When a company that gave track access is taken over, its grants move to the buyer, except a grant to the buyer itself. Grants that the taken-over company received end. When a company is removed, all grants that involve it end.

For tests, the console command `track_access_ui click <company-id> view|toggle`, `track_access_ui dump <company-id>` and `track_access_ui scroll <company-id> top|bottom` opens the window, clicks its buttons, scrolls it and prints its caption, scroll state and visible rows. It is available in debug builds, and in release builds only when the `OPENTTD_TEST_TRACK_ACCESS_UI=1` environment variable is set.

## 9.0) Company window

- The share summary shows the control threshold, your shares, the controller, all other share owners with their share counts, the price, the next trade costs and the unowned shares.
- Buy and Sell buttons trade 5 shares by default. Hold Ctrl for 1 share, or Shift for the maximum number of shares (all unowned shares to buy, or all your shares to sell).
- Buying asks for confirmation when the purchase gives control or costs more than 10% of your company money. The confirmation shows the total cost. Before the trade runs, the game checks the share count and the price again. If either changed, the game shows the new cost and asks again.
- Selling asks for confirmation when it loses control. Before the trade runs, the game checks the share count again.
- A disabled button shows a tooltip that says why trading is not possible.
- News warns when a company reaches 25 shares in another company or gains control with 51 shares. News is not shown for a trade between two AI companies.
- The finances window has its own Share Trading and Share Dividends lines for the current year and the two previous years.
