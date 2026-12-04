INSTALL OR UPDATE COINWISE, WAYFLARE, REALMPULSE AND QUESTIEDB FOR FOREVER

1. Extract this ZIP to a folder you can keep. Keep the updater files and the
   addons folder together.
2. Close World of Warcraft.
3. Double-click "Update WoW AddOns.cmd". If prompted, enter your _forever_ folder.
4. Launch WoW Forever. Enable Coinwise, Wayflare, RealmPulse and QuestieDB in
   AddOns if needed.
5. For desktop access, right-click the .cmd file and choose Send to > Desktop
   (create shortcut). On Windows 11 this can be under Show more options.

Run it again any time to update. It only replaces an addon when a newer version
is available, and your settings in the WTF folder and SavedVariables stay put.

WHAT IT INSTALLS
- Coinwise: decides what to vendor, auction or keep, and sells it for you.
- Wayflare: search NPCs and show them on the World Map. Needs QuestieDB.
- RealmPulse: a movable latency light.
- QuestieDB for Forever: NPC data that Wayflare reads.

The installer includes copies of Coinwise, Wayflare and RealmPulse. It also checks
their GitHub projects and installs whichever version is newer. QuestieDB is always
downloaded from its official Forever release and checked against its published
SHA-256 digest before installation, so it needs an internet connection. If
QuestieDB can't be verified, Wayflare is skipped.

To select a different game installation, delete forever-path.txt and run again.

CREDITS
QuestieDB is an independent project by Code: Logonz. Data credits from its
addon manifest: Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter,
Yttrium, and all other contributors, including historic Questie contributors.
Upstream source and releases: https://github.com/Questie/QuestieDB
Contributor history: https://github.com/Questie/QuestieDB/graphs/contributors
Licensing and notices: https://github.com/Questie/QuestieDB/blob/master/LICENSE.md
The official package includes its original notices and license files.
