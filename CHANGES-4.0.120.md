# 4.0.120 (server-only; on top of 4.0.119)
server/bot/wa-hub.js: the category menu (e.g. the "DOWNLOAD" list with 1-7) and the photo-editor
list now show a "0 - Back to menu" line. Reply "0" or type "back" to leave the category/photo-editor/
"type the ..." step and return to the main menu (from the main menu itself, it cancels instead).
Needs a VPS update (tools/vps.sh update); no app rebuild needed for this one.
