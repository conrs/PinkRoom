# Pink the Room

Native iPhone app (SwiftUI + ARKit) for the Draki Pink Hackathon. **Deadline 8:45 PM PT, Dec 4 2026.** This is a public repo: never commit secrets or keys (the server needs none).

Read these first:
- `docs/BRIEF.md`: what to build, the shared coordinate frame F, the API, the look, and what done means.
- `docs/CONTEXT.md`: the event rules, the live server, the anchor QR, colors, pictures of the big screen.

Rules that matter:
- #FFBAFF is the primary color.
- The demo runs entirely on the phone.
- The README says "Unofficial".
- Build order: lock onto the QR → spray and POST → render everyone's dots → send the room's shape.
- Fallback if sharing slips: painting alone, still POSTing, so the big screen fills.
- iOS 17+, no third-party packages. Keep the Xcode project in this repo root.

App icon: `design/AppIcon-1024.png` (1024×1024, no transparency). In Xcode, drag it into Assets.xcassets → AppIcon as the single 1024 "Any Appearance" image. `design/app-icon.py` regenerates it as SVG/HTML.
