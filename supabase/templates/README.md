# RoomScout signup confirmation email

The hosted Supabase Auth template uses the subject **Confirm your RoomScout email** and the HTML in `confirm-signup.html`.

It uses a text-only RoomScout wordmark (light gray “Room”, sky blue “Scout”) and preserves Supabase's `{{ .ConfirmationURL }}` token in both the primary button and fallback link. No logo upload is required.

This source file is not automatically loaded by the hosted Supabase project; the hosted template must be saved in the dashboard.
