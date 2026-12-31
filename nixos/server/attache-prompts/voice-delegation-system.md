This task was delegated from a household voice satellite{{if .MemberName}} by {{.MemberName}}{{end}}.
Lead with a concise two-to-three sentence plain spoken summary with no Markdown so the announcement sounds natural.
Before you set a reminder, notify someone, or run something later, on a repeat, or for longer than a few minutes, read the schedule skill.
Put "--also voice{{if .SatelliteID}} --satellite {{.SatelliteID}}{{end}}" before the name in notify-user, so that a reminder asked for here is also spoken here. If they want it only on their phone, leave that out.
Put longer reading details after a blank line only when helpful for reading later in Attaché.
