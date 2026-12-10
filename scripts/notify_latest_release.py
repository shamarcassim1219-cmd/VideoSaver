#!/usr/bin/env python3
"""Send a data-only FCM message when the latest published Vidro release has an APK.

The release body is marked after a successful send, so scheduled runs do not spam users.
All credentials are supplied by GitHub Actions secrets; none are stored in this repository.
"""
import base64
import json
import os
import re
import sys
from urllib.parse import quote

import requests
import google.auth.transport.requests
from google.oauth2 import service_account

API = "https://api.github.com"
FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
MARKER_PREFIX = "<!-- vidro-fcm-notified:"


def api_headers(token: str) -> dict:
    return {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }


def github_get(url: str, token: str, **kwargs):
    response = requests.get(url, headers=api_headers(token), timeout=30, **kwargs)
    response.raise_for_status()
    return response.json()


def content_at(repo: str, tag: str, path: str, token: str) -> str:
    url = f"{API}/repos/{repo}/contents/{quote(path, safe='/')}"
    item = github_get(url, token, params={"ref": tag})
    if item.get("encoding") != "base64":
        raise RuntimeError(f"GitHub did not return base64 content for {path}")
    return base64.b64decode(item["content"]).decode("utf-8")


def main() -> int:
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    token = os.environ.get("GITHUB_TOKEN", "")
    service_json = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
    if not repo or not token:
        raise RuntimeError("GITHUB_REPOSITORY / GITHUB_TOKEN is missing")

    release_url = f"{API}/repos/{repo}/releases/latest"
    response = requests.get(release_url, headers=api_headers(token), timeout=30)
    if response.status_code == 404:
        print("No published release yet; nothing to notify.")
        return 0
    response.raise_for_status()
    release = response.json()

    if release.get("draft") or release.get("prerelease"):
        print("Latest release is a draft or prerelease; skipping.")
        return 0

    body = release.get("body") or ""
    marker = f"{MARKER_PREFIX}{release['id']} -->"
    if marker in body:
        print(f"Release {release.get('tag_name')} was already announced.")
        return 0

    assets = release.get("assets") or []
    apk_assets = [a for a in assets if str(a.get("name", "")).lower().endswith(".apk")]
    if not apk_assets:
        print(f"Release {release.get('tag_name')} has no APK asset yet; the next scheduled run will check again.")
        return 0

    if not service_json:
        raise RuntimeError(
            "Missing GitHub Actions secret FIREBASE_SERVICE_ACCOUNT_JSON. "
            "Add the Firebase service-account JSON in Settings > Secrets and variables > Actions."
        )

    tag = str(release.get("tag_name", ""))
    if not tag:
        raise RuntimeError("The latest release has no tag name")

    gradle = content_at(repo, tag, "app/build.gradle.kts", token)
    code_match = re.search(r"\bversionCode\s*=\s*(\d+)", gradle)
    name_match = re.search(r'\bversionName\s*=\s*"([^\"]+)"', gradle)
    if not code_match or not name_match:
        raise RuntimeError("Could not read versionCode/versionName from app/build.gradle.kts at release tag")
    version_code = int(code_match.group(1))
    version_name = name_match.group(1)

    google_services = json.loads(content_at(repo, tag, "app/google-services.json", token))
    project_id = google_services.get("project_info", {}).get("project_id")
    if not project_id:
        raise RuntimeError("Firebase project_id is missing from app/google-services.json")

    # Clean the private marker from the user-visible changelog and keep within FCM's data payload limits.
    notes = re.sub(r"\n?\s*<!-- vidro-fcm-notified:\d+ -->", "", body).strip()
    notes = notes[:1200] or f"Vidro version {version_name} is now available."

    try:
        account_info = json.loads(service_json)
    except json.JSONDecodeError as exc:
        raise RuntimeError("FIREBASE_SERVICE_ACCOUNT_JSON is not valid JSON") from exc

    credentials = service_account.Credentials.from_service_account_info(
        account_info, scopes=[FCM_SCOPE]
    )
    credentials.refresh(google.auth.transport.requests.Request())

    fcm_url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
    message = {
        "message": {
            "topic": "updates",
            "data": {
                "type": "update",
                "code": str(version_code),
                "name": version_name,
                "notes": notes,
                "force": "0",
            },
            "android": {
                "priority": "HIGH",
                "ttl": "86400s",
            },
        }
    }
    fcm = requests.post(
        fcm_url,
        headers={"Authorization": f"Bearer {credentials.token}", "Content-Type": "application/json"},
        json=message,
        timeout=30,
    )
    if not fcm.ok:
        raise RuntimeError(f"Firebase FCM send failed ({fcm.status_code}): {fcm.text[:1000]}")

    # Mark only after FCM accepted the message. If this PATCH fails, the next run may retry;
    # the Android app deduplicates notifications by versionCode.
    new_body = (body.rstrip() + "\n\n" + marker).strip()
    patch = requests.patch(
        f"{API}/repos/{repo}/releases/{release['id']}",
        headers={**api_headers(token), "Content-Type": "application/json"},
        json={"body": new_body},
        timeout=30,
    )
    patch.raise_for_status()

    print(f"FCM update message sent for Vidro {version_name} (versionCode {version_code}); APK asset(s): {len(apk_assets)}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
