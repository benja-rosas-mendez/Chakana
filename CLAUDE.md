# Instructions for AI assistants

Follow [CONTRIBUTING.md](CONTRIBUTING.md). In particular:

- **Privacy:** never write real IP addresses, device names, local user names, paths,
  e-mail addresses, passwords or people's names into code, tests, commits, pull requests
  or comments. Use the placeholders listed in CONTRIBUTING.md (`192.0.2.10` for addresses).
  Results from the maintainer's own hardware are described generically
  ("on a real Time Capsule").
- **Never merge** a pull request without the maintainer's explicit approval.
- Work on short-lived branches with one pull request per change; CI must pass.
- English for code and UI, with Spanish translations for user-facing text.
- Never write code that overwrites user files. User files may be deleted only when the user
  chose them and confirmed: in the app through the delete dialog (local items go to the Trash;
  the dialog's default button is Cancel), in the command-line tool only with `--yes`. Apart
  from that, only Chakana's own temporary files (`.chakana-test-*`, `.chakana-*.partial`) may
  be deleted.
