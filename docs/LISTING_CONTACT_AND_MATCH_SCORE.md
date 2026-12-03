# Listing contact and personal Match Score

Dorm details read `get_listing_owner_profile(dormId)` for the owner's current public display name, saved avatar, and contact phone. The profile phone takes precedence over the older number copied into a listing; the explicit listing contact is the fallback when no profile number exists. Listing contact email stays unchanged. This does not overwrite any listing or owner record.

The query exposes only those four display fields for a visible listing, or one the caller owns/administers. It does not grant access to the owner's full private profile. Contact details refresh when opening/returning to details and every 30 seconds while that screen is focused and the app is active. The saved owner photo replaces the generic person icon when available; the icon remains only for missing/failed photos.

`ranking_score` is the general discovery/comparison ranking (ratings, distance, availability and preferences). It is not displayed as a personal Match Score anymore.

`preference_match_score` is the signed-in renter's dorm-fit percentage, plus an optional similar-tenant preference boost. The base score checks the renter's selected amenities, utilities, house rules, budget, location/radius, room/gender policy, curfew, parking, pets, furnishing, and LGU certification against the dorm. Search text, current GPS position, reviews, and Featured status do not change the base score. If the renter has not saved preferences, the score is null and no Match Score badge is shown.

The renter may explicitly opt in from Profile → Dorm Preferences to let a limited subset of selected categorical preferences contribute while they have an active tenancy. Those preferences are stored separately from their renter profile and are never returned to other users individually. Similarity is calculated per dorm only for preferences both sides have selected; dorms with fewer than three opted-in active tenants who have comparable preferences receive no boost. The average similarity can add up to 5 points to the personal Match Score (capped at 100); the card labels this separately as `+N similar`. No roommate pairing or compatibility between identified individuals is performed. The opt-in can be disabled at any time, which removes the stored preference snapshot. Scores are calculated on request and are not persisted into shared listing data.

Initial Search recommendations show the two highest personal matches (with general ranking as tie-breaker). The overall ranking and the existing booking/payment flows are otherwise unchanged.

Database migrations: `20261109141016_listing_owner_profile.sql` and `20261203120000_tenant_preference_similarity_matching.sql`. The similarity RPC returns only a dorm ID and rounded aggregate similarity, and is limited to authenticated callers.
