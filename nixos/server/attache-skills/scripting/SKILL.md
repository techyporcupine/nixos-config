---
name: scripting
description: Write a script that uses Home Assistant, needs a library, or installs a package.
---

# Scripting

## Home Assistant

Scripts can use the REST API at `$HA_URL` without a token or `Authorization` header, because a proxy adds it. They can read anything, call any service and render templates. For other Home Assistant changes, use your own tools.

## Libraries

Prefer the standard library and the Python libraries already installed: requests, beautifulsoup4, lxml, openpyxl, pypdf, icalendar, python-dateutil and pyyaml.

## Installing packages

Install a package only when it is really needed, with `uv`, `pnpm`, `go` or `cargo` (`pip` and `npm` work too).

1. Check that the exact name belongs to the well-known project, because lookalike names are a common trick.
2. Keep the safety settings as they are: new releases are skipped for a week, and install scripts are turned off. If they get in the way, tell the person.
