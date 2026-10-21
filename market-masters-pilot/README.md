# Market Masters Multiplayer Pilot

This static classroom pilot uses Supabase for sign-in, shared rooms, and game data. The project URL and public publishable key are configured once by the site owner in `config.js`; players do not enter them.

## Files

- `index.html` — static browser app for Vercel.
- `config.js` — public Supabase URL and publishable key. Replace the placeholder before publishing.
- `supabase/schema.sql` — database tables, row security, room functions, decision validation, and server-side round calculation.

## Supabase setup

The database schema has already been applied to the pilot project. The site owner should check that email/password sign-in and the app's Vercel URL are configured in Supabase Authentication. Keep email confirmation enabled if desired for the classroom.

The URL is `https://shqnrwpnndrkunzanlwb.supabase.co`. In `config.js`, replace `PASTE_YOUR_SB_PUBLISHABLE_KEY_HERE` with the project's `sb_publishable_...` key. This key is intended for browser use and relies on the database's row-level security. Never put a secret or service-role key in this file.

## Update the existing Vercel deployment

The deployed GitHub repository is `shreyasnairv/market-masters-pilot`, and the app files are in its inner `market-masters-pilot` folder, which is the Vercel project root.

1. Open that folder in the GitHub repository.
2. Choose **Add file → Upload files** and upload the updated `index.html` and new `config.js` from this package. Keep the existing `supabase` folder and `README.md` in place.
3. Commit the changes to `main`. Vercel should automatically create a new deployment from that commit.
4. Open the existing Vercel link after the deployment finishes. It should go directly to sign-in or the room lobby; nobody should see Supabase URL/key fields.

## Player flow and roles

1. Each person opens the same Vercel link and signs in or creates an account.
2. The faculty member chooses **Create a room (faculty)**. The database assigns faculty permissions to the account that creates that room and shows a 12-character join code.
3. Students choose **Join a room (student)** and enter that code. Joining an existing room gives them student permissions; selecting the faculty label cannot grant faculty privileges.
4. Students edit and save the shared decision draft. The room's faculty member submits it, selects the market event, and runs each round.

The pilot supports one shared team of up to five students and one faculty controller per room. A user can create their own room and act as its faculty controller, but must join another room with its code to participate there as a student.

## What the pilot enforces

- Authenticated room membership is required to read room data.
- The database checks that budgets total exactly ₹50 lakh and validates allowed decisions.
- Only the room's faculty member can change the event, submit and lock a decision, or run a round.
- Round calculations run in a database function; a room-and-round primary key prevents a second result from being stored for the same round.
- Each room has one shared team and one result per round. This pilot does not compare multiple competing teams in the same room.

The scoring calculation is an illustrative classroom model adapted from the supplied HTML. Because this pilot has one team per room, its market share is 100% by design; to compare teams, the data model and calculation need to be extended to support multiple teams competing inside one room. Treat scores as teaching prompts, not forecasts of real consumer behavior.
