# Owner dashboard request cleanup

- Cancelled QR/cash requests can be removed only when unpaid/rejected, without receipt evidence, a recorded payment, an allocated slot, a linked rental, or refund activity.
- Accepted cash requests can be removed after 30 elapsed days from `cash_accepted_at`, while still unpaid. Removal cancels the request and the existing notification trigger informs the renter. The owner must confirm the removal.
- Removal means `owner_removed_at` is set; the request disappears from the owner dashboard, but renter history, notifications and audit evidence remain. No payment, refund, rental or uploaded document is deleted.
- The database returns `owner_can_remove`; the UI does not decide eligibility from the phone clock. A guarded, row-locking RPC rechecks eligibility and listing ownership before removal. Payment confirmation and removal therefore cannot race successfully.
- Legacy awaiting-cash requests use their latest `updated_at` as the conservative acceptance date. New cash acceptances receive a server timestamp automatically.

The tenant-add form now opens a themed photo/address selection popup. Loading/error/retry states prevent stale selections from being submitted. Owner tabs do not shrink when list contents expand. The main list scrolls separately, with bottom safe-area padding.

Applied migration: `20261108142253_owner_request_cleanup.sql`. Rollback-only database tests: `supabase/tests/owner_request_cleanup.sql`; existing rental/refund regression suite: `supabase/tests/rental_completion.sql`.

Security advisor check found no newly introduced endpoint warning. Existing public RPC warnings and the existing disabled leaked-password protection setting were left unchanged, outside this request's scope. Physical Android popup, keyboard and large-font layout still need a device smoke test.
