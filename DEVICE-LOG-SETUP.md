# Vidro device login tracking

This update adds a **Device log** page to the license admin panel. It records explicit key sign-ins and blocked attempts from a second/new device, including the Android manufacturer/model, shortened device ID, result, reason, and timestamp. Background two-minute license checks are not logged as repeated logins.

## Required deployment steps

1. Update the Cloudflare Worker using `license-server-v2/worker.js` from this project. The existing D1 binding and secrets stay the same. The new `device_events` table is created automatically the first time the updated Worker handles a request.
2. Build and install the new Android app (`versionName` 1.0.3, `versionCode` 52). The app sends the phone model with its existing app-scoped device ID.
3. Open the admin page and choose **Device log**. Search by license key, device model, or device ID.

The audit log retains entries for 90 days. It does not collect GPS location or IP addresses. Full device IDs are kept server-side for matching; the admin list shows a shortened ID.
