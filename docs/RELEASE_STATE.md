# Miyori release state

Follows [RELEASE_PLAYBOOK_FOR_AGENTS.md](RELEASE_PLAYBOOK_FOR_AGENTS.md). Keep this short.

## Decisions (owner, 2026-12-11)
- Store name: **Miyori**. Package / bundle id: **com.apps.winka.miyori**. App Group: `group.com.apps.winka.miyori`.
- Couple plans only (no solo tier): one partner buys, both use them while paired (server couple grant).

  | Product id (same on both stores) | Type | USD | VND |
  |---|---|---|---|
  | `miyori_plus_monthly` | subscription, 1 month | 9.99 | 129.000 |
  | `miyori_plus_6months` | subscription, 6 months | 44.99 | 579.000 |
  | `miyori_plus_yearly` | subscription, 1 year | 69.99 | 899.000 |
  | `miyori_plus_lifetime` | one-time (Play) / non-consumable (Apple) | 149.99 | 1.899.000 |

  - Apple: the three subscriptions share one group, "Miyori Plus".
  - Play: three subscription products, each with one auto-renewing base plan.
  - Switching between periods inside the app is not built yet; users switch from the store's subscription page.
- Apple Family Sharing: leave OFF. It can't be turned off once on, and the couple grant already covers the partner.
- Play server allow-list: `MIYORI_PLAY_PRODUCTS=monthly:miyori_plus_monthly,monthly:miyori_plus_6months,monthly:miyori_plus_yearly,lifetime:miyori_plus_lifetime`; the same for `MIYORI_APPLE_PRODUCTS`.

## Done
- §1.1 Package id renamed in Android (namespace, applicationId, Kotlin dir, widget action) and iOS (bundle ids, App Group). Debug APK rebuilt OK.

## Next
- §1.2 signing, §1.3 AAB, §1.4 permissions audit, §1.5 iOS files, §1.6 fastlane texts, §1.7 release smoke test on emulator-5556.

## Missing on this PC (LEGION)
- `~/.secrets/` (play-publisher.json, keystore properties).
- Handy-Suite repo (`tool/play.py` source).
- The gstack browse skill.
- The playbook paths assume `C:\Users\Winka\...`.
