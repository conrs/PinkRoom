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

## Using the app

1. **Lock on:** point the phone at the pink QR, about a metre away. (Can't find it? "Paint solo" still sends paint to the big screen.)
2. **Spray:** hold the big button to spray at the crosshair, or paint with a finger. Pick from four pinks.
3. **Stencil:** pick a sponsor's logo from the strip, then press once to stamp it about 40 cm wide on the wall or table you're pointing at.
4. **Scrub:** switch to the sponge and rub the phone close to paint, within 45 cm. Paint fades, then disappears, on every phone and on the big screen.
5. **Find:** once the room is scanned, the server hides glowing pink gems on real surfaces. They appear within 1.5 m: tap one to claim it. "Finds 3/8" counts them.
6. **Your name:** tap "Add your name" so it shows next to your paint and finds on the projector.

While you paint, the phone also sends the room's shape and real colours (camera points, planes, the LiDAR mesh), so the big screen can draw the room around the paint.

## Build

Xcode 16+, iOS 17+, an iPhone with ARKit (LiDAR is a bonus, not required). No packages and no keys.

1. Open `PinkRoom.xcodeproj`.
2. Signing & Capabilities: pick your team, and change the bundle ID from `com.example.PinkRoom` to your own.
3. Run on a real iPhone (AR doesn't run in the simulator). Tests: `xcodebuild test -scheme PinkRoom -destination 'platform=iOS Simulator,name=iPhone 16 Pro'`.

## See it

- [The phone: Spray, Stencil, Scrub, Find](media/phone-modes.mp4)
- [The big screen: the room the phones mapped](media/projector-model.mp4)
- [Runware turns the mapped room into a real one](media/runware-room.mp4), and [side by side](media/model-vs-real.mp4)
- Live: https://network.con.rs/draki-pink-hackathon (scan the QR on the big screen to look around on your phone)

[Thank you to the sponsors](SPONSORS.md)

## Trailer (Runware video)

The big screen sends a still of the painted 3D room to Runware's video API (Seedance 2.5, 720p, 5 s), and plays the clip full screen at the finale: `https://network.con.rs/network/paint.html?trailer=1`.

## Roadmap: the city

- **Outdoors:** Apple's geo anchors (`ARGeoTrackingConfiguration`, supported in San Francisco) pin paint to latitude and longitude, so no QR is needed. Each city block is a room.
- **Indoors, with no QR:** a room is anchored by a saved `ARWorldMap` that the next phone recognises.
- **Rooms split as you walk:** more than about 15 m from the nearest paint starts a new room.

