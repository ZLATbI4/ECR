# GitHub releases

[CI](../.github/workflows/ci.yml) runs `./qa.sh test` on branch pushes, non-version tags and pull requests. For tags starting with `v`, [Release](../.github/workflows/release.yml) calls CI once and waits for it to pass. Both use GitHub's standard Apple Silicon `xcode-27` runner. Keep the interactive `./qa.sh full` review local.

## Protect the release

1. In the public repository, enable GitHub Actions. Under **Settings → Rules → Rulesets**, create an active tag ruleset for `v*`. Restrict creation, updates and deletions to trusted release maintainers using the bypass list. Protect the default branch and review changes to workflows and build scripts before tagging.
2. Under **Settings → Environments**, create **production**. Choose **Selected branches and tags** and add a **Tag** rule for `v*` only. A tag filter alone does not restrict who can create a tag. Optionally require a reviewer to approve each deployment.
3. Add the six values below as **Environment secrets** inside **production**. Keep them out of repository-wide secrets. Code at the tagged commit can access these credentials during release. Never tag unreviewed code. See [GitHub environment protection](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).

## Signing credentials

Use the same Apple team for both sets of credentials.

| Environment secret | Value |
| --- | --- |
| APPLE_CERTIFICATE_BASE64 | Base64 of a password-protected .p12 containing one Developer ID Application certificate and its private key |
| APPLE_CERTIFICATE_PASSWORD | The password chosen during .p12 export |
| APPLE_API_KEY_BASE64 | Base64 of the App Store Connect team API private key (.p8) |
| APPLE_API_KEY_ID | Key ID from the team key row |
| APPLE_API_ISSUER_ID | Issuer ID from the team keys page |
| SPARKLE_PRIVATE_KEY | Original base64 text exported by Sparkle generate_keys for the public key in Resources/Info.plist |

In Keychain Access, open **login → My Certificates**. Expand **Developer ID Application** and confirm it has a private key. If missing, the Account Holder can [create a Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with a signing request generated on this Mac. Install the downloaded certificate on that same Mac. Select the identity and export it as a password-protected .p12. Apple Development and Developer ID Installer identities cannot sign this release.

In [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), open **Users and Access → Integrations → App Store Connect API → Team Keys**. The Account Holder may need to request API access. Generate a dedicated key with the Developer role and save the .p8 immediately. Apple allows one download. Team keys apply across the team's apps. See [Apple's API key guide](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/).

On a trusted Mac, run each line separately with the actual file path and paste the clipboard into the matching secret before continuing.

```sh
base64 -i "$HOME/Downloads/DeveloperID.p12" | pbcopy
base64 -i "$HOME/Downloads/AuthKey_KEYID.p8" | pbcopy
```

Clear the clipboard with `pbcopy < /dev/null` after the last paste. Base64 is reversible. Keep the files and password in secure storage. GitHub supplies the release token automatically.

## Update signing

Keep a secure backup of the Sparkle signing key. The original key lives in the release maintainer’s Keychain under the account `local.zlatych.ECR`. After a SwiftPM build, the pinned tools are in `.build/artifacts/*/Sparkle/bin`. Compare `generate_keys --account local.zlatych.ECR -p` with SUPublicEDKey before exporting. To provision production, use the tool’s `-x` option with a private temporary file, pass its contents directly to the environment secret and remove the file. Never commit, print or double-encode the export. Existing installations require the original key.

After stapling, [appcast.py](../Scripts/appcast.py) signs the versioned image, verifies its signature against the embedded public key and signs the release feed. The feed includes the build number, minimum OS, bundle identifier, signing team and escaped notes. Publish appcast.xml alongside every stable DMG. The latest release asset URL must stay accessible. Use `python3 -B QA/updates.py` after a debug build for a local discovery and tampering test with an ephemeral key.

## Publish a version

Update CFBundleShortVersionString in Resources/Info.plist and increment CFBundleVersion. Commit and push the reviewed change. For example, for version 0.3.24 run the following from that commit.

```sh
git tag -a v0.3.24 -m "Engine Control Room 0.3.24"
git push origin v0.3.24
```

Only exact vMAJOR.MINOR.PATCH tags matching the app version can publish. The [release script](../Scripts/release.sh) signs both executables with secure timestamps, verifies the bundle, signs the DMG and submits it to Apple. The workflow requires Accepted status, staples the ticket to the DMG, checks Gatekeeper and generates SHA256SUMS.txt from the final file. The release includes generated notes, the versioned DMG and an identical copy named `Engine-Control-Room-arm64.dmg` for the permanent README link. The public signature identifies the developer and team.

If notarization times out, Apple may still be processing the submission. Inspect the submission history before retrying. Check existing releases and drafts before rerunning a failed upload. Never move a published tag. Download one DMG and SHA256SUMS.txt. Compare the output of `shasum -a 256 *.dmg` with the published digest before testing on a separate Mac. The first release lists only the versioned filename.
