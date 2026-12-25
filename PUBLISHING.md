# Publishing

Both packages are named `genderrecognition`: one on npm, one on PyPI. After the one-time setup below, a release is a version bump and a git tag. GitHub Actions publishes it with short-lived OIDC tokens, so no npm or PyPI token is stored anywhere.

## One-time setup

### npm

npm needs the package to exist before a trusted publisher can be added, so the first version is published by hand.

1. Sign in: `npm login` (use an account with two-factor authentication).
2. Publish the first version:

   ```sh
   cd js
   npm ci
   npm publish --access public
   ```

   `prepublishOnly` builds the package and runs the tests first.
3. On npmjs.com, open the package, then **Settings → Trusted Publisher → GitHub Actions**, and enter:
   - Organization or user: the GitHub owner of this repository
   - Repository: this repository's name
   - Workflow filename: `publish-js.yml`
   - Environment name: `npm`
4. In the same settings, under **Publishing access**, choose the option that requires two-factor authentication and disallows tokens. Later releases then only come from the workflow.

### PyPI

PyPI accepts a trusted publisher before the project exists, so no manual upload is needed.

1. Sign in at pypi.org and open **Your account → Publishing → Add a new pending publisher → GitHub**.
2. Enter:
   - PyPI project name: `genderrecognition`
   - Owner and repository name: this repository
   - Workflow name: `publish-python.yml`
   - Environment name: `pypi`
3. Publish the first version by pushing its tag (see below). The project is created on that first upload.

## Releasing a new version

Use [semantic versioning](https://semver.org): a patch for fixes, a minor for new methods or options, a major for breaking changes. The two packages are versioned separately.

### JavaScript

1. Update the version in three places: `js/package.json`, `js/package-lock.json` (run `npm install --package-lock-only`) and `js/src/version.ts`. A test fails when `package.json` and `version.ts` differ.
2. Add the changes to `js/CHANGELOG.md`.
3. Commit, then tag and push:

   ```sh
   git tag js-v1.0.1
   git push origin main js-v1.0.1
   ```

The `Publish JavaScript` workflow checks that the tag matches `package.json`, builds, tests and publishes with provenance.

### Python

1. Update the version in `python/src/genderrecognition/_version.py`.
2. Add the changes to `python/CHANGELOG.md`.
3. Commit, then tag and push:

   ```sh
   git tag py-v1.0.1
   git push origin main py-v1.0.1
   ```

The `Publish Python` workflow checks that the tag matches the version, tests, builds the wheel and the source archive, and uploads them to PyPI.

## Before tagging

```sh
(cd js && npm ci && npm run build && npm test && node scripts/smoke.mjs --auth-only)
(cd python && PYTHONPATH=src python -m unittest discover -s tests && PYTHONPATH=src python scripts/smoke.py --auth-only)
```

For a full check against the live API, set `GENDERRECOGNITION_API_KEY` and run the smoke scripts without `--auth-only`. Add `--audio call.wav` and `--image photo.jpg` to test uploads. This uses a few requests from the key's quota.

A published version can't be replaced. If a release is broken, publish a fixed version, then mark the broken one with `npm deprecate` or yank it on PyPI.

## MCP Registry listing

The hosted MCP server (`https://www.genderrecognition.com/mcp`) is listed in the official
[MCP Registry](https://registry.modelcontextprotocol.io) as `io.github.hamzaig/genderrecognition`.
The entry is `mcp/server.json`; the server itself is not in this repository.

To publish a change:

1. Edit `mcp/server.json` and raise its `version` (a published version cannot be changed).
2. Commit, then tag and push:

   ```bash
   git tag mcp-v1.0.1
   git push origin main mcp-v1.0.1
   ```

The `Publish MCP listing` workflow checks the tag against `server.json`, checks that the server
answers, verifies the `mcp-publisher` download with Sigstore and publishes with GitHub's OIDC token.
No secret is stored. The registry is in preview, so its rules may change.

## SDKs not published yet

Go and Swift 1.0.0 were released on 2026-12-25 (tags `go/v1.0.0` and `1.0.0`); their rows show how to release the next version. PHP 1.0.0 is on Packagist since 2026-12-25, from the mirror repository `hamzaig/genderrecognition-php` (see below). Rust 1.0.0 is on crates.io since 2026-12-25; later versions go out by tag (see below). Dart 1.0.0 is on pub.dev since 2026-12-25; later versions go out by tag (see below). Ruby 1.0.0 is on rubygems.org since 2026-12-25, released by tag (see below). .NET 1.0.0 is on nuget.org since 2026-12-25, released by tag (see below). Java 1.0.0 is on Maven Central since 2026-12-25 (see below). None has a publish workflow yet. First release of each:

| SDK | Registry | Account or setup needed | First release |
| --- | --- | --- | --- |
| Go | none (proxy.golang.org reads GitHub) | none | push tag `go/v1.0.0` |
| Swift | none (Swift Package Manager reads GitHub) | none; let the macOS job of `swift.yml` pass first | push a plain tag `1.0.0` |
| Rust | crates.io | sign in with GitHub, create a token | `cd rust && cargo publish --dry-run && cargo publish` |
| Ruby | rubygems.org | account with MFA | `cd ruby && gem build genderrecognition.gemspec && gem push genderrecognition-1.0.0.gem` |
| .NET | nuget.org | account, API key or Trusted Publishing | `dotnet pack src/GenderRecognition -c Release -o out`, then `dotnet nuget push` |
| Dart | pub.dev | Google account; optional verified publisher for the domain | `cd dart && dart pub publish` (first release is manual) |
| PHP | packagist.org | sign in with GitHub | Packagist reads `composer.json` from a repository root only: split `php/` into its own read-only repository (`git subtree split --prefix=php`), tag `v1.0.0` there, submit that repository |
| Java | Maven Central | Sonatype Central Portal account, DNS TXT record to verify `com.genderrecognition`, a GPG key | add the signing and Central plugins in a `release` profile, then `mvn -Prelease deploy` |

Notes:

- A plain `1.0.0` tag (Swift) versions the whole repository for Swift users; later Swift releases need their own plain tags.
- crates.io and Maven Central versions cannot be deleted. Check the README and version before the first publish.
- After a first release, add a tag-triggered publish workflow with trusted publishing where the registry offers it (crates.io, rubygems.org, nuget.org, pub.dev), as done for npm and PyPI.

### Releasing PHP

Packagist reads the mirror repository `hamzaig/genderrecognition-php`, which holds only the `php/` folder. Its GitHub hook tells Packagist about new tags. Never edit the mirror by hand.

```sh
# after the version bump (GenderRecognition::VERSION, php/CHANGELOG.md) is on main
git subtree split --prefix=php -b php-split
git push https://github.com/hamzaig/genderrecognition-php.git php-split:main
git push https://github.com/hamzaig/genderrecognition-php.git php-split:refs/tags/vX.Y.Z
```

### Releasing Rust

crates.io trusts the workflow `publish-rust.yml` of this repository (crate settings, Trusted Publishing), so no token is stored.

1. Bump `version` in `rust/Cargo.toml` and add a `rust/CHANGELOG.md` entry; merge to `main`.
2. Tag that commit `rust-vX.Y.Z` and push the tag. The workflow checks the tag against `Cargo.toml`, runs the tests and publishes.

### Releasing Dart

pub.dev accepts uploads from this repository's GitHub Actions for tags `dart-v{{version}}` (package Admin tab, Automated publishing), so no token is stored.

1. Bump `version` in `dart/pubspec.yaml` and `dart/lib/src/version.dart` (a test checks they match) and add a `dart/CHANGELOG.md` entry; merge to `main`.
2. Tag that commit `dart-vX.Y.Z` and push the tag. pub.dev rejects the upload if the tag does not match the version in `pubspec.yaml`.

### Releasing Ruby

rubygems.org trusts the workflow `publish-ruby.yml` of this repository (trusted publishing), so no API key is stored.

1. Bump `GenderRecognition::VERSION` in `ruby/lib/genderrecognition/version.rb` and add a `ruby/CHANGELOG.md` entry; merge to `main`.
2. Tag that commit `ruby-vX.Y.Z` and push the tag. The workflow checks the tag against the version, runs the tests, builds the gem and pushes it.

### Releasing .NET

nuget.org trusts the workflow `publish-dotnet.yml` of this repository (account settings, Trusted Publishing), so no API key is stored.

1. Bump `<Version>` in `dotnet/src/GenderRecognition/GenderRecognition.csproj` and add a `dotnet/CHANGELOG.md` entry; merge to `main`.
2. Tag that commit `dotnet-vX.Y.Z` and push the tag. The workflow checks the tag against the version, runs the tests on both builds, packs and pushes.

### Releasing Java

Maven Central has no tag-triggered workflow here: the bundle is built and signed on the maintainer's machine and uploaded in the Central Portal. The namespace `com.genderrecognition` is verified for the Portal account that signs in with GitHub.

1. Bump `<version>` in `java/pom.xml` and add a `java/CHANGELOG.md` entry; merge to `main`.
2. Run `java/scripts/bundle.sh <output folder>`. It builds and tests in Docker, signs with the release key in the Docker volume `gvr-maven-gpg` and writes `genderrecognition-X.Y.Z-bundle.zip`. On a machine without that volume, restore the key first (`gpg --import` of the backed-up secret key into the volume); otherwise the script creates a new key and sends its public half to keyserver.ubuntu.com.
3. At central.sonatype.com open Publish, Publish Component, upload the zip, wait for "Validated", then press Publish. A published version cannot be changed or deleted.
4. The files reach repo1.maven.org within about ten minutes. Recent Maven versions also check Central's list of known path prefixes, which is refreshed about daily; until a brand-new namespace is on it they refuse the download ("NOT allowed from central"). This only affects the first release of a namespace.

## n8n community node (`n8n/`)

The npm package `n8n-nodes-genderrecognition`. n8n only verifies a version that GitHub Actions published with a provenance statement, so releases go through `publish-n8n.yml`.

1. First version, by hand (npm needs the package to exist before a trusted publisher can be added): `cd n8n && npm ci --ignore-scripts && npm run build && npm run lint && npm publish --access public --ignore-scripts` (a plain `npm publish` is stopped by the package's `prepublishOnly` check, which only allows the release tool).
2. On npmjs.com, open the package, then **Settings → Trusted Publisher → GitHub Actions**: this repository, workflow `publish-n8n.yml`, environment `npm`.
3. Every later version: raise `version` in `n8n/package.json` (and `npm install --package-lock-only`), commit, then tag `n8n-vX.Y.Z` and push the tag.
4. To ask n8n to verify the node (so n8n Cloud users can install it), submit a workflow-published version at https://creators.n8n.io/nodes.

## Zapier integration (`zapier/`)

The Zapier app is `GenderRecognition` (id 254174 on developer.zapier.com). It is built with the Zapier Platform CLI, so the code here is the source of truth and the visual builder is not used.

1. Sign in once on the machine that pushes: `npx zapier-platform-cli login` (it stores a deploy key in `~/.zapierrc`).
2. Check and upload a version: `cd zapier && npm ci --ignore-scripts && npm test && npx zapier-platform-cli validate && npx zapier-platform-cli push`.
3. A new version: raise `version` in `zapier/package.json`, push, then `npx zapier-platform-cli promote <version>` once Zapier has approved the integration.
4. Publishing to the Zapier directory is requested on developer.zapier.com (**Publish**); Zapier reviews it first.

