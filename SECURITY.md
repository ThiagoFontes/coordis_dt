# Security Policy

## Supported versions

Only the latest published `0.9.x` release of each package is supported.

| Version | Supported |
| --- | --- |
| 0.9.x (latest patch) | Yes |
| < 0.9 | No |

The `main` branch is under development and may contain unreleased changes.
Security fixes are released as patch versions on pub.dev.

## Reporting a vulnerability

**Please do not open a public issue for a security vulnerability.**

Use GitHub's private vulnerability reporting:

1. Open the repository's **Security** tab.
2. Select **Report a vulnerability**.
3. Include:
   - the affected package and version;
   - a description of the issue and its impact;
   - reproduction steps or a minimal proof of concept;
   - any suggested fix or mitigation.

If private reporting is unavailable, contact the maintainer through GitHub
([@ThiagoFontes](https://github.com/ThiagoFontes)) to arrange a private channel.
Do not include exploit details in a public issue.

## What to expect

- We aim to acknowledge reports within **5 business days**.
- We aim to provide an initial assessment within **10 business days**.
- Timelines vary with severity and complexity.
- We follow coordinated disclosure and will credit reporters who want credit.

## Scope

This policy covers the packages in this repository:

- `cordis_dt`
- `cordis_dt_timer`
- `cordis_dt_group`
- `cordis_dt_loader`
- `cordis_dt_hmr`
- `cordis_dt_include`
- `cordis_dt_logger_console`
- `create_cordis_dt`

## Out of scope

- Vulnerabilities in third-party dependencies. Report those to the upstream
  project; this repository tracks them with Dependabot.
- Issues that require a compromised local environment, social engineering or
  physical access.
- Purely theoretical issues without a realistic impact.
- Unsupported versions (`< 0.9`).

## Security updates

Dependency alerts and security updates are enabled through GitHub Dependabot.
Fixed releases are published to pub.dev. Because pub.dev versions are
immutable, security fixes are shipped as new patch versions.
