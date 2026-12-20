# 4.0.12 - number change limit: 3 per day (was 3 in total)

- A phone can unlink and link a WhatsApp number as many times as it wants over time. The limit is now 3 pairings per phone per DAY (Sri Lanka day), not 3 in total.
- The old lifetime counters are ignored: every phone starts again with 3 for today.
- The Bots tab shows "n left today". After 3 in one day the phone is told to try tomorrow (or send a reset request to the Local Team).
- Admin: "give one more number change" still takes one off today's count.
- Server: server/bot/plans.js + server.js changed. Needs `vps.sh update`.
