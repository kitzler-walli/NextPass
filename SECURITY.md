# Security Policy

NextPass is a password manager, so security reports are taken seriously. Thank you for helping keep NextPass users safe.

NextPass is a modified version of [KeeForge](https://github.com/KeeForge/KeeForge). If an issue also affects KeeForge, please report it there as well.

## Supported Versions

Only the latest released version on each supported platform receives security
updates. Security issues in current TestFlight or other release-candidate builds
are also welcome when they could affect the next public release.

| Version | Supported |
| ------- | --------- |
| Latest release for each supported platform | ✅ |
| Older versions | ❌ |

## Reporting a Vulnerability

**Please do not report security vulnerabilities through public GitHub issues, discussions, or pull requests.**

Instead, report them privately:

1. Through GitHub's private vulnerability reporting: open the [Security Advisories page](https://github.com/kitzler-walli/NextPass/security/advisories/new) and click **Report a vulnerability**, or
2. by email to support@app4that.at.

Please include as much of the following as you can:

- A description of the vulnerability and its impact
- Steps to reproduce, or a proof of concept
- Affected version(s) and platform (iOS or macOS version, device or hardware)
- Any suggested fix or mitigation

### What to expect

- We will acknowledge your report within **7 days**.
- We will keep you informed as we investigate and work on a fix.
- Once a fix is released, we will credit you in the advisory (unless you prefer to remain anonymous).

Please give us a reasonable amount of time to address the issue before any public disclosure.

## Scope

In scope:

- The NextPass apps for iPhone, iPad, macOS, and Apple Watch
- The NextPass browser extension and the Mac app's loopback bridge
- The iOS and macOS AutoFill extensions
- KDBX parsing, writing, and cryptography
- Keychain, App Group, and local storage handling
- Cloud sync and network features
- macOS-specific security boundaries documented in [`docs/macos-security-notes.md`](docs/macos-security-notes.md)

Out of scope:

- Vulnerabilities in third-party services (e.g., cloud storage providers)
- Issues requiring a jailbroken device or physical access to an unlocked device
- Weaknesses in the KDBX format itself rather than NextPass's implementation
