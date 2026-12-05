# Who's here? (iOS): brief for MacDev, Draki Pink Hackathon, 2026-12-04

The hackathon wants a native phone app and a public repo. Submissions close at **8:45 PM**. This is a native SwiftUI client for the live web page at https://network.con.rs/draki-pink-hackathon. It uses the same API and the same data, so people on the web and in the app see one room. **Unofficial**: made by Matt, a hacker there, not by Draki. Say so in the app.

Judges weigh UI/UX and a fast, well-executed product. Make it small, smooth and fully pink.

## Repo

- New **public** GitHub repo (suggest `conrs/whos-here-ios`). It must hold no secrets; the API needs none.
- SwiftUI, iOS 17+, no third-party packages. QR scanning with VisionKit `DataScannerViewController` or AVFoundation; QR images with CoreImage `CIQRCodeGenerator`.
- README: what it is, a screenshot, "Unofficial", and how to run it.

## Screens

1. **Who's here?**: the wall. "Teams" first, then "People". Pull to refresh, plus polling every 15 s. Header "Who's here?" (Shrikhand), the count line "N teams, M people so far", and an "Unofficial" pill.
2. **Add yourself** (a sheet): name (required); "Want a teammate? (Teams are 2 max.)" with Yes, looking / No, flying solo; Tonight I'm building; I'd love to meet someone who; Ask me about; Links (one per line); Email (optional, never shown).
3. **Signed in**: "You're on the page as Diego", with Start a team / Edit team / Leave team. Team cards: name, members, We're building, We need (hot pink, bold), and "Join this team" unless the team is full (2), which shows "Full".
4. **Start or edit a team** (a sheet): name (60 max), We're building, We need.
5. **Build this with me**: a feedback box at the bottom of the wall ("Send to Matt").

Stretch, matt's idea: **join a team by scanning a teammate's QR**, so you go and find them in person. It needs a server change, so ask on the Linux side first.

## Look

- Background #ffe4f0, ink #2a0a1c, hot pink #ff2e8a, muted #7a3a58, rules #f3b6d0, cards white.
- Headings Shrikhand (Google Fonts, OFL: bundle the .ttf); body DM Sans.
- References: the live web page; shots in notes/media/network/draki-ex/ (7-how.png shows the whole flow).

## API (base https://network.con.rs, JSON)

The personal code (`code`) is the only credential. Keep it in the Keychain. There's no login.

- `GET /v1/rooms/draki-pink-hackathon/teaser` gives `{room:{title,open,theme}, wall:[{name, blurb, asks, offers, team, teamRef, ...}], teams:[{ref,name,building,needs,members:[firstNames]}]}`. Field names: check the live response.
- `POST /v1/rooms/draki-pink-hackathon/join` with `{name, team: "looking"|"solo", blurb, asks, offers, topics: [], links: ["x.com/me"], email}` gives `{code}`. It needs at least one link **or** an email. Topics must be `[]`.
- `GET /v1/rooms/me?p=<code>&room=draki-pink-hackathon` returns you, including `team` (the ref).
- `POST /v1/rooms/team/start|join|leave|edit` with `{p, room, name?, building?, needs?, team?}`. Errors: `team_full` 409, `no_team` 409, `bad_name` 400, `not_in_room` 403.
- `POST /v1/rooms/draki-pink-hackathon/feedback` with `{text, p?}`.
- CORS: the Worker refuses browser Origins it doesn't know. A native app sends no Origin header, so it's fine.

## Done means

- It runs on matt's iPhone. TestFlight if time allows (the web page already offers "Request the app" to iPhone visitors, and the requests come to matt).
- The public repo is pushed, with a README and a screenshot.
- A 60-second demo path: open, add yourself, see the wall, start a team, someone joins.
