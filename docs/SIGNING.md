# Signing and notarization

macOS opens a downloaded app without a warning only if its maker has signed it with a certificate from Apple, and Apple has checked it for malware ("notarized" it). Both need a membership in the [Apple Developer Program](https://developer.apple.com/programs/). The build does all the rest by itself as soon as the repository has five secrets.

Without them everything works as before: the signature is ad hoc, it shows damage but not who made the app, and the Homebrew cask takes care of the first start.

## What to get from Apple

1. **The certificate.** Its kind is *Developer ID Application*, and only the account holder can make it.
   - On a Mac, open Keychain Access and choose **Keychain Access > Certificate Assistant > Request a Certificate From a Certificate Authority…**. Type your email address, choose **Saved to disk** and save the request.
   - On [developer.apple.com/account/resources/certificates](https://developer.apple.com/account/resources/certificates), add a certificate of the kind **Developer ID Application**, give it the request, and download the certificate. A double-click puts it into the keychain.
   - In Keychain Access, under **My Certificates**, export it as a `.p12` file with a password. The private key has to be in it.
2. **The key for the notarization.** On [appstoreconnect.apple.com](https://appstoreconnect.apple.com/access/integrations/api), under **Users and Access > Integrations > App Store Connect API**, make a *team key* with the role **Developer**. Download the `.p8` file, which is possible only once, and note the **Key ID** and the **Issuer ID** on the same page.

Keep both files in a safe place. Whoever has them can sign programs in your name.

## The secrets

On GitHub, under **Settings > Secrets and variables > Actions** of the repository:

| Secret | What it is |
| --- | --- |
| `SIGNING_CERTIFICATE` | The `.p12` file as text: `base64 -i certificate.p12 \| pbcopy` |
| `SIGNING_CERTIFICATE_PASSWORD` | Its password |
| `NOTARY_KEY` | The text in the `.p8` file |
| `NOTARY_KEY_ID` | The Key ID |
| `NOTARY_ISSUER_ID` | The Issuer ID |

The next tag is signed and notarized. Its release has the answer of Apple as `notarization.json`, and `scripts/publish.py` then leaves out of the cask what is only for apps that are not notarized. Only builds of tags see the secrets.

## What happens to those who have the app

An update from an ad-hoc signed version to a signed one works as always. After that, Gümüşay only installs updates signed by the same team (`UpdateInstaller.verify`), so a certificate of another team would need a download by hand. macOS asks once more whether the app may use the microphone, because it knows apps by their signature.

## On your own Mac

```bash
export SIGN_IDENTITY="Developer ID Application: …"   # as security find-identity -p codesigning shows it
export NOTARY_KEY=~/AuthKey.p8 NOTARY_KEY_ID=… NOTARY_ISSUER_ID=…
bash scripts/build.sh
```

## The hardened runtime

Every build uses the hardened runtime, also the ad-hoc signed ones, so that all tests run with it. [resources/Gumusay.entitlements](../resources/Gumusay.entitlements) says what it has to allow: recording, plug-ins that others have signed, and plug-ins that write machine code while they run. The AI service needs none of that.
