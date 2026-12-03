# Contributing

Thanks for taking the time to contribute. Bug reports, feature requests, documentation and
code are all welcome.

## Before you start

- **Search existing issues** to avoid duplicates.
- **Open an issue first** for large features or changes that touch the agent bridge, the Xcode
  project, or the hook format.
- **Keep upstream compatibility in mind.** Large parts of `boringNotch/` come from
  [boring.notch](https://github.com/TheBoredTeam/boring.notch). Prefer small, isolatable seams
  over rewriting upstream files, so future upstream changes stay mergeable.

## Setting up

Requirements: macOS 14+, a Mac with a notch, and Xcode 16 or newer.

```bash
git clone https://github.com/<your-username>/NotchMate.git
cd NotchMate
git checkout -b feature/<short-name>
```

Build:

```bash
xcodebuild -project NotchMate.xcodeproj -scheme NotchMate \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" build
```

Run the app from `build/Build/Products/Debug/NotchMate.app`. The optional clipboard model is
not required: `./scripts/fetch-model.sh` downloads it if you want to test the AI actions.

## Making changes

- Follow the existing style. The project uses Swift 5 language mode with targeted concurrency.
- Test the feature in the running app, not just the build. The notch panel and agent bridge
  have failure modes a compiler cannot catch.
- Keep commits focused. Explain the *why* in the message.
- UI changes: include a screenshot or recording in the pull request.

## Pull requests

- Target `main`.
- Describe what changed and why; link related issues.
- Keep unrelated refactors out of a bug-fix PR.
- Be responsive to review comments, and be patient — this is a small project.

## Reporting bugs

Include:

- macOS version, Mac model and NotchMate version.
- Steps to reproduce, expected vs. actual behaviour.
- Screenshots or logs if applicable. Logs are prefixed `[NotchMate]` and `[LocalModel]`.

Do not paste API keys, tokens, private transcripts or full `~/.claude/settings.json` files into
an issue.

## Security

Please do not open public issues for security problems; see [SECURITY.md](SECURITY.md).

## License

By contributing, you agree that your contribution is licensed under the GPL-3.0, the same
license as the rest of the project.
