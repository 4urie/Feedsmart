# FeedSmart Supabase Setup

1. Open your Supabase project, then go to SQL Editor.
2. Run `schema.sql` to create the `public.pigs` table and policies.
3. Get your Project URL and anon public key from Project Settings > API.
4. Create a `.env` file in the project root:

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-anon-public-key
```

5. Run the app:

```powershell
flutter run
```

You can also pass the values without a `.env` file:

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://your-project-ref.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=your-anon-public-key
```

If those values are not provided, FeedSmart still starts with local mock data.

The current policies allow anonymous read/write access because the app does not
have user login yet. Add authentication before using this with real farm data.
