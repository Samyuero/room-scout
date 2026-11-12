# Listing contact and personal Match Score

Dorm details read `get_listing_owner_profile(dormId)` for the owner's current public display name, saved avatar, and contact phone. The profile phone takes precedence over the older number copied into a listing; the explicit listing contact is the fallback when no profile number exists. Listing contact email stays unchanged. This does not overwrite any listing or owner record.

The query exposes only those four display fields for a visible listing, or one the caller owns/administers. It does not grant access to the owner's full private profile. Contact details refresh when opening/returning to details and every 30 seconds while that screen is focused and the app is active. The saved owner photo replaces the generic person icon when available; the icon remains only for missing/failed photos.

`ranking_score` is the general discovery/comparison ranking (ratings, distance, availability and preferences). It is not displayed as a personal Match Score anymore.

`preference_match_score` is a separate percentage of the signed-in user's saved profile preferences that the dorm satisfies. Selected amenities, utilities and rules each count individually. Budget, location/radius, room/gender policy, curfew, parking and the other saved preferences contribute when selected. Search text, current GPS position, reviews and Featured status do not change that percentage. Without saved preferences it is null and no Match Score badge is shown. It is computed in memory, not persisted into shared listing data.

Initial Search recommendations show the two highest personal matches (with general ranking as tie-breaker). The overall ranking and the existing booking/payment flows are otherwise unchanged.

Database migration: `20261109141016_listing_owner_profile.sql`. Rollback-only verification: `supabase/tests/listing_owner_profile.sql`.
