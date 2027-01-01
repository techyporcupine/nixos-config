---
name: schedule
description: Remind or notify someone, or run something later, on a repeat, or for longer than a few minutes, with the crontab and notify-user commands.
---

# Schedule and notify

## Reminders and scheduled jobs

`crontab -l` lists the jobs. `crontab -` replaces the whole list, so always keep the other lines. To add a one-time reminder:

```sh
{ crontab -l; echo "$(date -d '2 days 19:00' '+%-M %-H %-d %-m *') notify-user alice \"Take out the trash\" # once"; } | crontab -
```

1. Run `date` to see the current time, and let `date -d` do the date math. Times are local. If the time has already passed today, ask what the person meant.
2. Write exactly five time fields. End the line with `# once` for a one-time job, which is removed when it starts. Leave that out for a repeating job.
3. Check the output, which says when each one-time job will run. Tell the person the day and time, especially if you had to choose one, such as 7 pm for "after supper".

## Telling people things

`notify-user NAME "MESSAGE"` tells a person something, in the apps they chose. Use `household` as the name only when someone asks to tell everyone.

- `--also voice` before the name also says it out loud in the house. `--via voice` only says it out loud. Say that they will hear it only if the command includes one of these.
- `notify-user --help` shows the other channels, and how to save a person's choice when they ask for one.

## Longer jobs

- Save a script in `/var/cache/attache-scripts` and use its full path in the crontab.
- Jobs keep running after your turn ends and do not wake you, so have the script call `notify-user` itself.
- To do research on a schedule, have the job run `attache research start --for NAME`. Read the research skill first.
- If a restart interrupts a one-time job, it starts again from the beginning. Make starting over safe, for example by skipping steps that are already done.
- Output goes to `/var/cache/attache-scripts/cron/cron.log`.
