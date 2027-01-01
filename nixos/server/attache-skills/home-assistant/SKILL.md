---
name: home-assistant
description: Check or control the house with the hab command, including lights, climate, locks, sensors, calendars, to-do lists, history, automations, helpers and dashboards.
---

# Home Assistant

`hab` prints JSON with the answer in `.data`. It is already signed in: a proxy adds the real token, so `HAB_TOKEN` holds a placeholder.

## Find, read, act

```sh
hab entity search kitchen | jq -c '.data'
hab entity list -d light -b | jq -c '.data'
hab entity get climate.living_room | jq '.data'
hab action call light.turn_on -e light.kitchen -d '{"brightness_pct": 40}'
hab action call weather.get_forecasts -e weather.home -d '{"type":"daily"}' -r
```

1. Find the entity ID with `search` or `list` before you act. There are more than a thousand entities, so filter by domain (`-d`) or area (`-a`), and add `-b` for only IDs and names. Many devices have no area, so search by name if an area looks empty.
2. After an action that matters, such as a lock or the thermostat, read the entity again and report the state it is in.

You can see whether a garage door is open, but not move it, so say that right away when someone asks. For an automation about an open door, use `sensor.garagesensors_door_1_state` or `sensor.garagesensors_door_2_state`. Two targets are refused because they include the doors: `all`, and the area or floor `outside`. List the entity IDs instead.

## Other everyday commands

- `hab entity history ENTITY -s START -e END`, with ISO times.
- `hab calendar list ENTITY`, which covers the next 7 days unless you give `-s` and `-e`.
- `hab todo items ENTITY` and `hab todo add ENTITY "Milk"`.
- `hab template render "{{ states('sun.sun') }}"`, for calculations over many entities at once.

## Changing how the house works

Read `hab guide TOPIC` first, for example `automation`, `dashboard` or `helpers`. `hab guide list` shows the topics, and `--help` works on every command. Add `--plan` to a change to preview it, and ask before you delete or replace something that nobody mentioned.

## Refusals

An error with `oblivigate` in it, or HTTP 403, means the request is not allowed, because it could move a garage door or its reply could contain a password or key. That covers restarts, backups, error logs, user accounts, and the setup forms of integrations. Do not look for a way around it. Tell the person what they would need to do themselves in Home Assistant.

## From a script

Use `hab`, or the REST API at `$HA_URL` with no token or `Authorization` header.
