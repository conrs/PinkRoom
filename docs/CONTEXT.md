# Context: everything behind this app

## The event

Draki Pink Hackathon, Fri Dec 4 2026, 4 to 11 PM, Wefunder, 1885 Mission St, San Francisco. Luma: https://luma.com/8itaqp8x. Rules: https://draki.ai/pinkhackathon

- **Build a consumer mobile app.**
- **#FFBAFF must be the primary color.**
- **Run the whole demo on your phone (native app).**
- Teams of up to two people.
- **Submit a public GitHub repo** by **8:45 PM** at https://draki.ai/pinkhackathon/application. The form asks for the project name, a one-line description, the repo, participants and their emails, and the tools used.
- Schedule: 6:30 dinner, 8:45 submissions close, 9:00 first round of judging, 10:00 final pitches and awards.
- The organizers' hint: "don't ship AI slop". No judging criteria are published. Matt's own focus: UI/UX and a fast, well-executed product.
- Runware powers the trailer: a still of the painted room becomes a 5 s video (Seedance 2.5 image-to-video).
- Sponsors, on the "Tools used" list: OpenAI, LingCode, Runware, Context.dev, Boat, TrustedRouter by NYTE.
- **Context.dev** (a $400 prize for best use) powers two things: opening a room from any event link (web scrape: title, date, sponsors), and **logo stencils** (brand API: each sponsor's logo, sprayed onto the wall in pink). See BRIEF.md.

## What Matt is building

1. **Who's here?** (live web, already shipped): https://network.con.rs/draki-pink-hackathon. People scan a QR, add themselves, start or join a team of 2, and send Matt feedback ("Build this with me"). The projector view is `?screen=1`. Brief for a native version: [WHOS-HERE-BRIEF.md](WHOS-HERE-BRIEF.md).
2. **Pink the Room** (this repo, the submission): spray pink onto the real room through the camera. All phones share one space by locking onto a printed QR, and the big screen shows the room's 3D shape filling in, with the paint on it. Full brief: [BRIEF.md](BRIEF.md).

The pitch: "I hacked on the hackathon: a native app for the room, built in the room."

## The server (live, nothing to build)

Base URL `https://network.con.rs`, JSON, no login and no keys. A native app sends no Origin header, so CORS doesn't apply.

Room slug: `draki-pink-hackathon`.

- `POST /v1/rooms/draki-pink-hackathon/paint` takes `{who?, device, dots:[{x,y,z,nx,ny,nz,r,c}]}`. Up to 300 dots per call. `c` is one of draki, hot, rose or bubblegum. Errors: 400 bad_dots, 429 (back off).
- `GET /v1/rooms/draki-pink-hackathon/paint?since=<id>` returns `{dots:[{id,dev,who,x,y,z,nx,ny,nz,r,c}], next}`, up to 2000 per page.
- `POST /v1/rooms/draki-pink-hackathon/scan` takes `{device, points?:[[x,y,z]] (≤500), planes?:[{id, kind:"horizontal"|"vertical", poly:[[x,y,z],...]}] (≤20)}`.
- `GET /v1/rooms/draki-pink-hackathon/scan?since=<id>` returns `{points, next, planes}`.
- All coordinates are in metres, in the room frame F, which is defined in BRIEF.md. If the scan endpoints return 404, they aren't deployed yet; Matt has a command staged for that.

Big screen: https://network.con.rs/network/paint.html. Pictures of it with fake data are below.

## The anchor

`img/anchor-qr.svg` is the room's QR. Matt prints it, tapes it somewhere fixed, and measures its printed width: that number is `ANCHOR_WIDTH_M`. A QR is a weak ARKit reference image, so add a pink frame around it if detection struggles.

## Colors

- **#FFBAFF** is the primary (required).
- Ink #2a0a1c, hot #ff2e8a, rose #e6007e, bubblegum #ff8ac4.
- Fonts: Shrikhand for headings, DM Sans for body (both OFL on Google Fonts; bundle the .ttf files).

## Pictures

![Big screen: room scan with paint](img/projector-room-scan.png)
![Big screen: paint only](img/projector-paint.png)
![Who's here? web flow](img/whos-here-web-flow.png)
