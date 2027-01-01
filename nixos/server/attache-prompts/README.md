# Attaché prompts

These files are the prompts Attaché sends to language models on beryllium. They started as copies of Attaché's defaults (`internal/prompts/defaults/` in github.com/bowmanjd/attache).

To change one, edit it, commit, push, and run `git pull` in `~/nixos-config` on beryllium. No rebuild or restart is needed: `attache.service` sees this directory of the checkout directly.

- Most prompts change on their next use. The `*-system.md` prompts change when a conversation's agent process next starts, which can be 15 idle minutes later.
- `{{.DriverName}}` and similar are filled in by Attaché. `attache prompts list` shows which ones each prompt accepts.
- If a file is missing or invalid, Attaché uses its default. Invalid files are logged in `journalctl -u attache`.
- An empty file turns off `voice-live-system`, `voice-delegation-system`, `progress-phrases`, `voice-to-web-notice` or `web-system`. `web-system`, which applies to web chats, starts out empty.
- This repository is public, so keep names and other family details out of these files.
- Longer instructions belong in a skill: a directory with a `SKILL.md` in `../attache-skills`, which Atty reads only when it is needed. It applies with `git pull`, like the prompts, from the next agent process. Skills for the `attache` command come with Attaché, and one here with the same name replaces them.
- `voice-live-system` repeats the reminder instructions from the `schedule` skill and the basics of the `home-assistant`, `history`, `research` and `web` skills, because reading a skill would make the speaker wait. Change them together.
