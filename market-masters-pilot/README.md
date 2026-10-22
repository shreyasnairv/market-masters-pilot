# Market Masters · Classroom Edition

Market Masters is a classroom strategy simulation with a focused, editorial interface. It uses Supabase for Google sign-in, shared rooms, and game data. The project URL and public publishable key are already saved in `config.js`; players never enter these settings.

## Sign-in and roles

The app offers Google sign-in only. After signing in, each person chooses **Faculty** or **Student**. Students join with a room code. Faculty enter a private six-digit PIN before the server will create a room. The PIN is checked in the database, and only a slow bcrypt hash is stored there. The server also limits each signed-in account to five incorrect PIN attempts in a 15-minute window.

## Change the existing faculty code to a six-digit PIN

The existing pilot database already has the app's tables. In the Supabase SQL Editor, open the updated `supabase/faculty-access-migration.sql` and run it. It updates the room-creation function to require a six-digit PIN and adds failed-attempt throttling. It does not change room data.

Choose a PIN that is not an obvious sequence or repeated digit. Run this query in the Supabase SQL Editor, replacing `REPLACE_WITH_YOUR_SIX_DIGIT_PIN` with your chosen six digits. Keep it private and share it only with instructors; never commit the real PIN to GitHub or put it in the browser app.

```sql
insert into mm_private.faculty_settings(singleton, faculty_code_hash)
values (true, extensions.crypt('REPLACE_WITH_YOUR_SIX_DIGIT_PIN', extensions.gen_salt('bf', 12)))
on conflict (singleton) do update
set faculty_code_hash = excluded.faculty_code_hash;
```

To change the PIN later, run the same query with the new value.

## Publish the updated app

The GitHub repository is `shreyasnairv/market-masters-pilot`. The Vercel project root is the inner `market-masters-pilot` folder.

1. Open the inner `market-masters-pilot` folder on GitHub.
2. Choose **Add file → Upload files** and upload the updated `index.html` from this package. Leave `config.js` in place.
3. Commit to `main` and wait for Vercel to finish the deployment.
4. Open `https://market-masters-pilot.vercel.app`, sign out if already signed in, and confirm the page offers **Continue with Google** only.
5. Sign in, choose **I’m faculty**, enter the private six-digit PIN, and create a test room. In another Google account, choose **I’m a student** and join using the room's 12-character code.

## Database and security notes

- The faculty code is checked by a server-side database function, not by a browser-only check.
- A six-digit PIN is convenient but has less entropy than a long password. Per-account throttling slows online guessing; share it only with instructors and rotate it if it is exposed.
- Authenticated room members can read their room. Only faculty members can submit decisions, select events, and run rounds.
- Decisions are checked for valid choices and a budget totaling exactly ₹50 lakh.
- Round calculations run in the database, and each room can store only one result for each round.
- This pilot has one shared team per room; it does not compare multiple teams in the same room.
- The Google OAuth client secret stays in Supabase. Never put it or a Supabase secret/service-role key in the browser app.
