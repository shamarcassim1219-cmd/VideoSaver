# Vidro release push notifications

The Android app subscribes to the Firebase Cloud Messaging topic `updates`. The GitHub workflow
`.github/workflows/notify-release.yml` checks the latest published GitHub Release every five minutes.
It waits until an `.apk` asset is attached, sends a high-priority data-only FCM message, and adds a
hidden marker to the release body after Firebase accepts the message. The marker prevents duplicate
notifications. Polling is intentional: it also works when the existing APK-publishing workflow creates
a release with GitHub's `GITHUB_TOKEN` (GitHub does not trigger another workflow from that event).

## One-time GitHub setup

1. In Firebase project `vidro-aeb6d`, enable the **Firebase Cloud Messaging API (V1)**.
2. Create a Google Cloud service account and grant it permission to send Firebase Cloud Messaging messages
   (the `Firebase Cloud Messaging API Admin` role is sufficient).
3. Create a JSON key for that service account.
4. In the GitHub repository, open **Settings → Secrets and variables → Actions → New repository secret**.
5. Name the secret exactly `FIREBASE_SERVICE_ACCOUNT_JSON` and paste the entire service-account JSON file as its value.
6. Push the project. After the workflow appears under Actions, you can select **Notify Vidro users about new releases → Run workflow** to test the latest published release.

Do not put the service-account JSON file or its private key in the repository or APK.

## Requirements

- A published GitHub Release with an `.apk` asset attached.
- The release tag must point to a commit containing `app/build.gradle.kts` and `app/google-services.json`.
- The installed app must have opened at least once so it can subscribe to the `updates` topic.
- Android notification permission must be allowed for Vidro. On Android 13 and newer, check Settings → Apps → Vidro → Notifications.

The notification is only shown on app versions whose installed `versionCode` is lower than the release's `versionCode`.
