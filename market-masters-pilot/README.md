# Market Masters Multiplayer Pilot

This is a deployable starting point for a classroom pilot with one shared team of up to five students and one faculty controller. It converts the standalone simulation into a shared room: students use individual accounts, decisions are stored centrally, and faculty submits and runs each round.

The files are ready for review, but the application is **not connected to a Supabase account or deployed**. It needs a Supabase project and the setup below before anyone can sign in. Do not put a Supabase service-role key in the HTML.

## Files

- `index.html` — static browser app; suitable for Vercel static hosting.
- `supabase/schema.sql` — database tables, row security, room functions, decision validation, and server-side round calculation.

## Set up the database

1. Create a Supabase project for the pilot.
2. Open the project's SQL Editor and run `supabase/schema.sql` once.
3. In Supabase Authentication, enable email/password sign-in. For a controlled classroom, keep email confirmation on and have players confirm their accounts before the session.
4. Copy the project URL and public publishable/anon key from the project's API settings. The browser needs these two values. It must never receive the service-role key.
5. Confirm Realtime is enabled for the project. The SQL file adds the rooms, team decisions, and results tables to the `supabase_realtime` publication. If a table is already in that publication, remove its duplicate `alter publication ... add table` line before rerunning the script.

## Deploy the static site

1. Put `index.html` in a Git repository (it can be at the repository root).
2. Import that repository into Vercel as a static site. No build command is needed; set the output directory to the folder containing `index.html` if Vercel does not detect it automatically.
3. Open the Vercel URL, enter the Supabase project URL and public key, then connect. These values are saved only in that browser.
4. Create an account for the faculty member. The faculty member signs in and creates a room; the app displays a 12-character room code.
5. Each student creates an individual account, signs in, and joins with the room code. The room accepts up to five student accounts.
6. Students edit and save the shared decision draft. Faculty submits it to lock the round, selects the market event, and runs the round. All room members can see saved decisions and published results.

## What the pilot enforces

- Authenticated room membership is required to read room data.
- The database checks that budgets total exactly ₹50 lakh and validates allowed decisions.
- Only faculty can change the event, submit and lock a decision, or run a round.
- Round calculations run in a database function; a room-and-round primary key prevents a second result from being stored for the same round.
- Each room has one shared team and one result per round. This pilot does not compare multiple competing teams in the same room.

## Review before a live class

Use separate faculty and student accounts on separate devices. Check that a saved edit appears on other devices, a student cannot lock or run a round, a budget other than ₹50 lakh is rejected, the room stops admitting students after five join, rounds advance once, and everyone sees the same result after refresh. Also confirm that authentication email delivery and Realtime work in the chosen Supabase project.

The scoring calculation is an illustrative classroom model adapted from the supplied HTML. Because this pilot has one team per room, its market share is 100% by design; to compare teams, the data model and calculation need to be extended to support multiple teams competing inside one room. Treat scores as teaching prompts, not forecasts of real consumer behavior.
