# Contributing

Issues and pull requests are welcome. Contributions are accepted under the [AGPL-3.0](LICENSE).

- Texts in the app are written in Turkish as `L("…")` and translated in `resources/en.lproj`. `python3 scripts/check-strings.py` finds missing ones.
- When you take code, a library or a model from another project, keep its notices and add it to [THIRD_PARTY.md](THIRD_PARTY.md). Its license has to be compatible with the AGPL-3.0.
- Never put model weights into the repository or the app. The user downloads them after seeing their license.

## Releasing

1. If the version keeps something new in projects, add its own project to `app/Tests/GumusayCoreTests/Earlier` (the first line of `scripts/earlier-projects.sh` makes it). Set the new version in `VERSION`, write `docs/releases/<version>.md`, and commit.
2. Push the tag `v<version>`. The Build workflow tests and builds the app, checks that the build can update itself, and makes a draft release.
3. Run `python scripts/publish.py` with `GITHUB_TOKEN` set. It publishes the draft and commits the new cask to `Casks/gumusay.rb`: this repository is its own Homebrew tap. Pull that commit.
4. The Released workflow then installs the release with Homebrew and updates the previous release to it.

[docs/SIGNING.md](docs/SIGNING.md) says how releases get signed with a certificate of Apple and notarized.
