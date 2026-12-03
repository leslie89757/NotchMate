# Security Policy

## Reporting a vulnerability

Please report security issues privately through GitHub's
[Report a Vulnerability](https://github.com/leslie89757/NotchMate/security/advisories/new)
form rather than in a public issue.

Include the affected version, macOS version, reproduction steps and any relevant logs. You can
expect an initial response within a few days.

## Scope

NotchMate runs unsandboxed by design: it binds a local Unix socket, reads agent configuration
and transcript files, enumerates processes and uses Apple Events for jump-to-terminal. Reports
that are especially useful:

- A way for another local process to inject agent events or approvals through the bridge.
- A way for hook input to cause code execution, path traversal or arbitrary file writes.
- Credential or transcript data leaving the machine.

The app has no telemetry and makes no network requests on its own. The optional model download
is a plain HTTPS download from Hugging Face, initiated only by `scripts/fetch-model.sh`.
