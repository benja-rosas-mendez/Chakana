# Contributing to Chakana

## Workflow

- `main` always builds and passes its tests.
- Every change goes on a short-lived branch (`feature/…`, `fix/…`, `docs/…`, `chore/…`)
  and arrives through a pull request.
- CI must be green before merging. Pull requests are merged with **Squash and merge**,
  and only by the maintainer.
- Releases are tagged with semantic versions (`v0.1.0`, `v0.2.0`, …).
- Code, comments, commit messages, pull requests and the user interface are written in
  American English. User-facing text also gets a Spanish translation.

## Privacy: never publish personal or device details

This applies to code, tests, comments, commit messages, pull request titles and
descriptions, review comments, issues and logs pasted anywhere in the repository.

Never include:

- Real IP addresses, host names, MAC addresses or network names (Wi-Fi SSIDs).
- Device names, such as the name given to a Time Capsule, or serial numbers.
- Local user names, home folder paths (`/Users/<name>/…`) or computer names.
- Passwords, keys or tokens, even old or fake-looking ones.
- E-mail addresses or names of people, other than the public author fields Git records.
- Disk contents or file names from someone's real volumes.

Use placeholders instead:

| Instead of            | Write                                             |
| --------------------- | ------------------------------------------------- |
| a real IP address     | `192.0.2.10` (reserved for documentation, RFC 5737) |
| a device name         | `Time Capsule` or `<device name>`                 |
| a user or home folder | `<user>`, `~/chakana`                             |
| a password            | `<password>`                                      |

When pasting command output from a real device, replace those values before posting.
If something slips through, edit it out and also delete the old revision from the
edit history (GitHub keeps it: open **edited ▾** on the description or comment).
