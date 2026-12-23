# Security Policy

Visor is designed with strict local-first privacy guarantees:

- **100% On-Device Processing:** Webcam frames are analyzed in memory via Apple Vision and immediately discarded. No video or images are ever saved to disk or transmitted over the network.
- **Localhost-Only Authenticated API:** The intent stream (`127.0.0.1:47777`) requires a per-user bearer token stored at `~/.visor/token` with `0600` permissions. Wildcard browser CORS headers are intentionally disabled.
- **Explicit Consent for System Actions:** Real macOS Accessibility clicks (`kAXPressAction`) are disabled by default and require both explicit menu toggle and macOS Accessibility permission.

## Reporting a Vulnerability

Please report security issues privately through GitHub Security Advisories on the repository rather than opening a public issue.

Maintained by **Carolina SI / AI** (a DBA of **MR Dula Enterprises LLC**).
