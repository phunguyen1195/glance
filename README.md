# Glance

An iPhone app and Home Screen widget, in Swift and SwiftUI, for sharing short messages with friends.

This is an early prototype: the widget shows messages read from a Supabase table.
Accounts, friends, sending and push notifications are still to come.

## Set it up from a fresh clone

You need Xcode with the iOS SDK, and a free [Supabase](https://supabase.com) project.

1. **Create the test table.** In your Supabase project, open the SQL editor, paste in
   `supabase/step1.sql` and run it once.
2. **Add your Supabase values.** The project won't build without this file. From the project folder:

   ```bash
   cp Shared/SupabaseSecrets.swift.example Shared/SupabaseSecrets.swift
   ```

   Open the new file and replace both placeholders with your project URL and **publishable**
   (or legacy anon) key. Never use a secret or service_role key.
   With the placeholders left in, the app and widget show data labelled as sample.
3. **Run it.** Open `Glance.xcodeproj`, choose the Glance scheme and an iPhone simulator, and press Run.
4. **Add the widget.** On the Home Screen, touch and hold an empty spot, then add the Glance widget.

## Run it on a real iPhone

Signing values live in a local file, so they stay out of the repository:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Fill in your Apple team ID and an app identifier of your own, then choose your iPhone in Xcode and press Run.
The widget's identifier is made from the app's by adding `.widget`.

## Good to know

- The widget asks iOS to refresh about every 15 minutes; iOS decides the actual time.
  Refresh in the app asks for an immediate update.
- If a refresh fails, the widget keeps the last good message and marks it SAVED.
- Git ignores `Shared/SupabaseSecrets.swift` and `Config/Local.xcconfig`. Never commit either.
