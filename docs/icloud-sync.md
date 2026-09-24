# iCloud sync

TalkRemind can keep statistics and settings in step across several Macs. Sync is opt-in per Mac (Settings › iCloud) and off by default.

## What syncs

| Data | Transport | Rule |
|---|---|---|
| Settings (sensitivity, style, exempt apps, quiet hours, per-app overrides), app language, menu bar icon style | iCloud key-value store, key `settings.v1` | The newer side wins. Pause and per-app snoozes stay on the Mac where they were set. |
| `typing_runs`, `nudges`, `dictation_events`, `speed_samples` | CloudKit private database, zone `TalkRemindData`, one record per row | Rows are append-only, so there are no conflicts. Each Mac uploads the rows it created and inserts rows from other Macs. |

These stay on each Mac: launch at login, the chosen dictation app, onboarding and calibration state, and `minute_stats` (the table has no writers).

No text content is ever stored, so none is synced either. The records hold counts, timestamps, bundle IDs and style names. The Settings caption says this in the user's language.

"Alle Daten löschen" with sync on deletes the CloudKit zone. Every other Mac receives that as a zone deletion and erases its local statistics too; the confirmation dialog warns about this. When the iCloud account signs out or switches, rows that came from other Macs are removed locally.

## Code map

- `Sources/TalkRemindCore/DatabaseSync.swift`: `SyncSchema` (the synced columns and their types), reading rows as sync values, idempotent insert of remote rows, `SettingsSync.merge`. Covered by `DatabaseSyncTests`.
- `Sources/TalkRemindCore/Database.swift`: migration `v2_sync_identity` adds `uuid` (unique, becomes the record name `<table>:<uuid>`) and `origin` (`local`/`remote`) to the four tables. Every local insert reports its record name to the sync observer.
- `Sources/TalkRemind/CloudDataSync.swift`: the `CKSyncEngine` delegate (an actor). Its engine state is saved to `~/Library/Application Support/TalkRemind/cloud-sync-state.json`.
- `Sources/TalkRemind/CloudSyncCoordinator.swift`: the entitlement check, the opt-in toggle, account status, settings sync, and polling every 5 minutes and after wake.

## Why it is off in current builds

CloudKit and the key-value store need restricted entitlements, and macOS only launches an app with those if a matching provisioning profile is embedded. Without the profile, `Scripts/sign.sh` signs the app exactly as before. The app then detects the missing entitlements at runtime (`CloudSyncCoordinator.isSupportedByBuild`), shows "In diesem Build nicht verfügbar" and never touches CloudKit, which would crash without them.

## One-time setup (Apple Developer account)

1. **Identifiers › App IDs › `com.talkremind.app`:** enable the iCloud capability and choose "Include CloudKit support".
2. **Identifiers › iCloud Containers:** create `iCloud.com.talkremind.app` and assign it to the App ID from step 1.
3. **Profiles:** create a **Developer ID** provisioning profile for `com.talkremind.app` (macOS). Download it and save it as `Scripts/TalkRemind.provisionprofile`. The file is gitignored; alternatively point `TALKREMIND_PROVISIONING_PROFILE` at it.
4. **CloudKit schema:** Developer ID builds use the Production environment, and Production does not create record types on first write. Import `Scripts/cloudkit-schema.ckdb` into the Development environment, then deploy it to Production in the CloudKit Console:

   ```bash
   xcrun cktool save-token --type management
   ```

   ```bash
   xcrun cktool import-schema --team-id 4952CT778U --container-id iCloud.com.talkremind.app --environment development --file Scripts/cloudkit-schema.ckdb
   ```

   Then open CloudKit Console › `iCloud.com.talkremind.app` › Schema › "Deploy Schema Changes…".
5. Build as usual (`Scripts/install.sh`, then `Scripts/sign-and-notarize.sh`). `sign.sh` prints `iCloud entitlements applied` when the profile was picked up.

## Checking it

- Settings › iCloud shows "Aus" (not "In diesem Build nicht verfügbar"); switch sync on.
- Log file `~/Library/Logs/TalkRemind/talkremind.log`, category `sync`: `iCloud data sync started`, `applied settings from iCloud`.
- Settings › Entwickler › Live-Datenbank: rows from another Mac appear with `origin = remote`.
- CloudKit Console › Records, zone `TalkRemindData`: one record per row.

## Limits

- No push notifications, so another Mac's rows arrive within about 5 minutes, after wake, or via "Jetzt synchronisieren". Push would need the `aps-environment` entitlement in the profile.
- Schema changes to a synced table need a new `SyncSchema` entry, a matching `.ckdb` change and a Production deploy before the release that writes the new field.
