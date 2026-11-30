# Changelog

## 1.2.0

- Integrated the new burgundy, copper, cream and walnut identity into the standard Flutter entry point. Home actions open the existing online room, join, lobby, rules, challenges and account routes.
- Introduced a original vector identity with Arabic typography, a walnut oval board, original court faces and an Egyptian Shayeb, a patterned card back, and custom artwork for avatars and reactions.
- Split the game table into board, hand and navigation components. The private hand has automatic disjoint pair badges, hint and sort controls, and horizontal scrolling with card expansion.
- Added a guided one-round practice flow against the computer. It uses the same manual card selection and phase transitions as normal play.
- Replaced five card effects with original procedural paper and felt foley, kept independent preferences for sound, volume, haptics and motion, and serialized audio start/stop commands.
- Restored production Supabase hosting, deployed the game and media functions, and added automatic room recovery. See [the connectivity report](PRODUCTION_CONNECTIVITY.md).
