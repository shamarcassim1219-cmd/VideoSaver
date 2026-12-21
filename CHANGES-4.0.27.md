# 4.0.27 (server only)
Freefire: the profile-check step (added in 4.0.26) can now use an API that needs a fixed "region" code
alongside {uid} - added a "region" field to the check config, filled in on the server, used in both the
path and body templates (e.g. https://host/api/data?region={region}&uid={uid}&key=...).
No app rebuild needed; admin-only change, see message for the exact values to paste into Shamar.
