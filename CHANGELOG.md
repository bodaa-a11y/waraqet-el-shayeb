# Changelog

## 1.4.0

- Added five Egyptian computer characters with original shaded SVG portraits, separate moves and reactions.
- Practice rooms support two to six seats and three difficulty settings. The computer chooses from public face-down slots and uses its own cards to find pairs.
- Animated each local computer action in sequence with cancellable, non-blocking timers. The table shows thinking, card selection, discards and the final reveal.

## 1.3.0

- Rebuilt online room challenges with 150 Egyptian prompts, three difficulties, and a private per-match deck. The room host can add up to 12 custom prompts.
- Each eligible round offers the losing player three face-down cards. Choosing one reveals it for the room. The player can replace the cards twice or skip the challenge.
- Added a synchronized timer and voting, custom vector artwork, and branded sharing through the system share sheet. Voice and video capture stay in temporary device storage and sharing requires an explicit consent step.

## 1.2.0

- Integrated the new burgundy, copper, cream and walnut identity into the standard Flutter entry point. Home actions open the existing online room, join, lobby, rules, challenges and account routes.
- Introduced a original vector identity with Arabic typography, a walnut oval board, original court faces and an Egyptian Shayeb, a patterned card back, and custom artwork for avatars and reactions.
- Split the game table into board, hand and navigation components. The private hand has automatic disjoint pair badges, hint and sort controls, and horizontal scrolling with card expansion.
- Added a guided one-round practice flow against the computer. It uses the same manual card selection and phase transitions as normal play.
- Replaced five card effects with original procedural paper and felt foley, kept independent preferences for sound, volume, haptics and motion, and serialized audio start/stop commands.
- Restored production Supabase hosting, deployed the game and media functions, and added automatic room recovery. See [the connectivity report](PRODUCTION_CONNECTIVITY.md).
