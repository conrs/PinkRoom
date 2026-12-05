# Pink the Room

Spray pink paint onto a real room through your iPhone camera. Every phone locks onto one printed QR code, so everyone's paint lands in the same real places, and the venue screen shows the room filling with pink in 3D.

Built at the Draki Pink Hackathon, San Francisco, Dec 4 2026. **Unofficial:** made by Matt, a hacker there, not by Draki.

- iPhone app: SwiftUI + ARKit (this repo)
- Server: https://network.con.rs (paint and room-scan API, no login)
- Big screen: https://network.con.rs/network/paint.html
- Logos and event pages via Context.dev: sponsors' logos become pink stencils, and any event link becomes a room

- Build brief (shared coordinate frame, API, look): [docs/BRIEF.md](docs/BRIEF.md)
- Event rules, server, anchor QR, pictures: [docs/CONTEXT.md](docs/CONTEXT.md)

![The big screen](docs/img/projector-room-scan.png)

## See it

- [The phone: Spray, Stencil, Scrub, Find](media/phone-modes.mp4)
- [The big screen: the room the phones mapped](media/projector-model.mp4)
- Live: https://network.con.rs/draki-pink-hackathon (scan the QR on the big screen to look around on your phone)

[Thank you to the sponsors](SPONSORS.md)

## Trailer (Runware video)

The big screen sends a still of the painted 3D room to Runware's video API (Seedance 2.5, 720p, 5 s), and plays the clip full screen at the finale: `https://network.con.rs/network/paint.html?trailer=1`.

## Roadmap: the city

- **Outdoors:** Apple's geo anchors (`ARGeoTrackingConfiguration`, supported in San Francisco) pin paint to latitude and longitude, so no QR is needed. Each city block is a room.
- **Indoors, with no QR:** a room is anchored by a saved `ARWorldMap` that the next phone recognises.
- **Rooms split as you walk:** more than about 15 m from the nearest paint starts a new room.

