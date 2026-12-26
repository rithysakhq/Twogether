# Shared acceptance vectors

`contract-v1.json` contains synthetic open, waiting, revealed and skipped days followed by invalid projections. Clients must reject inconsistent states before rendering or caching them. A visible pair of answers requires both contributions and the revealed state. Tests in Swift and Kotlin consume this file. The database independently enforces membership and projection.

The visual assets here are the original two-letter mark. Rebuild the PNGs from the repository root with `swift tools/DrawNotes.swift` on macOS. The source uses Core Graphics only.

The invitation cases in `invites-v1.json` check the single accepted HTTPS route and rejected lookalikes. They cannot grant access to a pair. `reminder-v1.json` checks time bounds and rejection of stale taps. `sunday-v1.json` checks the order and composition of private weekly drafts.
