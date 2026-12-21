# 4.0.26
Freefire box:
- The ID-confirm step before paying now shows for every service (Guild Glory, Like Bot, Level Up), not only
  once a profile-check API is set up. Without one it just asks the user to double check the ID; with one it
  also shows the account found (or a warning if none was found).
- Each order in "Your orders" now has a small info icon (bottom right) - tap it to see exactly where it stands:
  sending / sent to reseller and processing / delivered / failed, the ID, qty, when it was ordered/finished,
  what was paid, and any error message. Works the same for Guild Glory, Like Bot and Level Up.
Syntax-checked only (no Flutter SDK here) - please build once.
