# Security

## Reporting a problem

Please don't describe a security problem in public. If the [Security page](https://github.com/alptekinsunnetci/Gumusay/security) has the button **Report a vulnerability**, use it. If not, [open an issue](https://github.com/alptekinsunnetci/Gumusay/issues/new) that only says that you have found one, and you will be told where to send the rest: what someone could do with it, how to repeat it, and which version of Gümüşay and macOS you use. Türkçe de yazabilirsiniz.

Only the newest version gets fixes. The app looks for a new version once a day, unless you turned that off.

## What the app guards against

- **Updates** come only over HTTPS from the releases of this repository. The app compares the disk image with the published SHA-256 checksum, and checks the name, the version and the code signature of the new copy before it takes the place of the old one. From the first version that is signed with a Developer ID, only the same team can replace it.
- **Projects and audio files** can come from anybody. A project cannot point to files outside its own folder, and numbers that make no sense are refused.
- **The hardened runtime** of macOS keeps the code of other programs out of the app. Plug-ins that you have installed are the exception: they run inside the app and can do what it can, so install only those that you trust.
- **Models** for the AI are downloaded from fixed addresses after you agree, and compared with known checksums. They are data, not programs.

What the app sends is on the page **Privacy** of **Gümüşay > About Gümüşay**.
