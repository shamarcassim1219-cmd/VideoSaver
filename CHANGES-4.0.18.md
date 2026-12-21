# 4.0.18 (app + server) - December Season Offer, version on the login screen

This build is 4.0.17 (wallet / Pro fix: claimNumber, proFor) plus the changes below.

## December Season Offer
- The 30 days Pro gift is now the "December Season Offer". The server opens it only in December (Sri Lanka time):
  from 1 January the card no longer shows and Claim is refused (`season_over`), whatever date the phone has.
- New card design (ticket style), "Claim offer" button, "CLAIMED" stamp after claiming. No "for each phone" text.
- Wallet history shows the claim as "December Season Offer".

## Login screen
- The app version is shown small at the bottom right of the green header.

Server changes: `plans.js` (giftSeason, giftStatus, giftClaim), `server.js`, `ms-extra.js` -> run `tools/vps.sh update`.
