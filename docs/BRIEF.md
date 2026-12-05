# Pink the Room (iOS): brief for MacDev, Draki Pink Hackathon, 2026-12-04

**Deadline: submissions close 8:45 PM** at https://draki.ai/pinkhackathon/application (project name, one line, public GitHub repo, up to 2 participants, tools used). Event rules: a consumer mobile app; **#FFBAFF must be the primary color**; the whole demo runs on the phone (native app); public repo. Their hint: "don't ship AI slop". Unofficial: made by Matt, a hacker there.

People spray pink paint onto the real room through their phone cameras. Everyone's paint lands in the same real places, because every phone measures from one printed QR code (the anchor). The venue projector shows the room filling with pink in 3D. Judged on UI/UX and a fast, well-executed product.

## The loop

1. **Find the anchor.** Open the app, point at the anchor QR (printed, taped at a fixed spot). Once ARKit sees it: haptic tap, "Locked on. Spray away."
2. **Spray.** Hold the big pink button. Each frame (about 20 Hz), raycast from the screen centre, or the touch point, into the scene. On a hit, add a paint dot at that point and its normal, sized 3 to 6 cm with a little random jitter, so it looks like spray.
3. **Sync.** Batch new dots every 500 ms and POST them. Poll for others' dots every 1 s and render them too.
4. **Pick a pink:** four swatches, #FFBAFF first and the default ("draki": #FFBAFF, "hot": #ff2e8a, "rose": #e6007e, "bubblegum": #ff8ac4). Optional name, for the projector leaderboard.

**Stretch, only if the core works:**
- Tap an object to segment it (Vision `VNGenerateForegroundInstanceMaskRequest`, iOS 17), then fill its mask region with dots in one go.
- LiDAR scene mesh (`sceneReconstruction = .mesh`) on Pro phones, for painting on any surface. Other phones use planes plus `estimatedPlane` raycasts.

## Shared space (the important part)

- **Anchor:** `ARImageTrackingConfiguration` won't do, because we need world tracking. Use `ARWorldTrackingConfiguration` with `detectionImages` = one `ARReferenceImage` made from the anchor QR PNG, with its **physical width in metres** (a constant `ANCHOR_WIDTH_M`; matt measures the print and tells you).
  - QR PNG: https://network.con.rs/network/qr/draki-pink-hackathon.svg (render to PNG, or matt sends the print file). A QR is a weak ARKit image (low texture), so print it with a pink frame and text around it if detection struggles.
- **Coordinates: the room frame F**, built the same way on every phone from the image anchor. This keeps "up" up on the projector.
  - Origin: the anchor's position (the QR centre).
  - Y: world up, `(0,1,0)`. ARKit's world frame is gravity-aligned.
  - Z: the QR's facing direction, flattened to horizontal. ARImageAnchor's image normal is its local +Y axis (column 1 of the transform); set its y component to 0 and normalise. If the QR lies flat (the flattened length is under 0.3), use its local +Z (column 2), flattened, instead.
  - X: Y × Z.
  - Store every dot as `p_F = inverse(F) * p_world`, with normals rotated by inverse(F)'s rotation. Render remote dots with `F * p_F`. Metres.
- Keep the latest image-anchor transform. If ARKit re-detects the QR, update it, and all dots follow.
- Before lock: don't send anything. Show a "Point at the pink QR" coach overlay.

## Room shape (the projector builds a 3D model of the room as people explore)

After lock, every phone also tells the server what the room looks like, in the same frame F as the paint:

- **Every 1 s:** up to 300 of `ARFrame.rawFeaturePoints.points`, transformed into F (sample evenly if there are more).
- **When an `ARPlaneAnchor` is added or updated:** its outline. Take `geometry.boundaryVertices` (local to the anchor), transform each by `anchor.transform` then into F. `id` = the anchor's UUID string; `kind` = "horizontal" or "vertical" from `alignment`. Send up to 20 planes per call; send a plane again whenever it grows.
- **LiDAR phones** (`ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)`): also sample up to 300 vertices per second from updated `ARMeshAnchor`s (`geometry.vertices`, transformed by `anchor.transform` then into F).
- `POST /v1/rooms/draki-pink-hackathon/scan` with `{ device, points: [[x,y,z], ...] (≤500), planes: [{ id, kind, poly: [[x,y,z], ...] (3 to 64) }] (≤20) }`. Answers `{ok:true}`. 400 for bad input, 429 to back off.
- The server dedupes points to 5 cm, so resending the same wall costs nothing. `GET /v1/rooms/draki-pink-hackathon/scan?since=<id>` returns `{ points, next, planes }` if the app wants to show the shared room faintly too (optional: draw others' planes as faint #FFBAFF outlines, which looks great when a second phone walks in).
- Projector: https://network.con.rs/network/paint.html shows the room's shape filling in, with the paint on top.

## Rendering

- RealityKit (or SceneKit, whichever is faster to ship). Dots as small flat discs oriented to the normal (or spheres), unlit material in the chosen colour, slightly emissive, so they read as paint.
- Use instancing or merged meshes. Expect up to about 20k dots in the room. If it gets slow, cap what's drawn to the newest 8k.

## API (base https://network.con.rs, JSON, no secrets, no login)

- `POST /v1/rooms/draki-pink-hackathon/paint` with `{ who?: "Ana", device: "<random id kept on the phone>", dots: [{x,y,z,nx,ny,nz,r,c}] }`. Up to 300 dots per call. x/y/z/nx/ny/nz/r are numbers (metres; r is the radius); `c` is one of "draki", "hot", "rose", "bubblegum". The response is `{ok, n}`. Errors: 400 bad_dots, 429 rate_limited (back off 2 s).
- `GET /v1/rooms/draki-pink-hackathon/paint?since=<id>` gives `{dots:[{id,x,y,z,nx,ny,nz,r,c,who}], next}`. Pass `next` as `since` on the next poll. Up to 2000 per page; loop while a page is full.
- `device` lets the app skip its own dots when they come back: filter by the `dev` field returned on each dot.
- No Origin header from a native app, so CORS doesn't apply.

## Look

- **Primary #FFBAFF** (rule): the spray button, the chrome and the default paint. Ink #2a0a1c for text. Hot #ff2e8a only as an accent.
- Shrikhand headings (bundle the OFL .ttf from Google Fonts), DM Sans body.
- Camera full screen; one big round spray button at the bottom centre; swatches above it; a small "Unofficial" pill top left; a dot counter top right ("3,412 dots of pink").

## Done means

1. On matt's iPhone: lock onto the QR, spray, and the paint stays put as you walk around.
2. A second phone (or the projector) sees the same paint.
3. The public repo is pushed, with a README (what, how, Unofficial) and a screenshot or GIF.
4. A 60-second demo: lock on, spray the table, the projector lights up pink, someone else adds paint.

**Fallback if sharing slips:** solo painting on one phone with the same UI, plus "Send to the big screen", which POSTs anyway. The projector still fills.

## Stretch: any room, not just this one

Matt wants to paint a second venue too (Agent Funk). Don't hard-code the room:
- Each room has its own slug and its own QR, which encodes `https://network.con.rs/<slug>`.
- On launch, scan for any QR with Vision (`VNDetectBarcodesRequest`) and read the slug from its URL.
- Build the `ARReferenceImage` **at runtime** from that QR (`ARReferenceImage(cgImage, orientation:, physicalWidth:)`), rendering `https://network.con.rs/network/qr/<slug>.svg` or using the detected code's crop. Physical width: a per-room constant, entered once (a "QR width in cm" field), defaulting to the Draki value.
- Use `/v1/rooms/<slug>/paint` and `/v1/rooms/<slug>/scan` throughout. Big screen: `https://network.con.rs/network/paint.html?room=<slug>`.
- The server only accepts paint for rooms Matt has opened (404 otherwise): show "This room isn't open for paint yet."

Do this only after the Draki room works end to end.

## Browse rooms

`GET https://network.con.rs/v1/rooms/paint-rooms` returns `{rooms:[{slug, title, dots, scanned}]}`: every room open for paint, busiest first. In the app, a "Rooms" sheet lists them. Opening one shows that room's paint and shape in a 3D preview (SceneKit orbit, no AR), and "Paint here" only works once you're locked onto that room's QR. The big screen does the same: `paint.html?room=<slug>`, with a room list down the left, and `&cycle=30` steps through the rooms that have paint every 30 seconds.

![Big screen with two rooms](img/projector-rooms.png)

## Logo stencils (Context.dev)

Each room has a list of brands (its sponsors). Context.dev's brand API supplies their logos, and you spray a logo onto the wall as a pink stencil.

- `GET https://network.con.rs/v1/rooms/<slug>/stencils` returns `{stencils:[{domain, title, color, logo}]}`. `logo` is an absolute URL on network.con.rs (`/v1/rooms/<slug>/stencils/<domain>.png`), so load it like any image. It's usually a PNG; if the Content-Type is `image/svg+xml`, skip that stencil.
- **Picker:** a horizontal strip of logos just above the spray button. Tap one to turn it on, tap it again to go back to free spray.
- **Spraying a stencil:** on a hold, raycast once at the centre of the screen. Rasterize the logo into a ~48×48 grid and keep the cells with alpha > 0.5. If the logo has an opaque background (no alpha), keep the cells whose luminance differs from the corner pixel's. Place one dot per cell on the hit plane, centred on the hit point, scaled so the logo is about 40 cm wide, oriented to the surface normal with gravity up (the logo's top towards world +Y, or for a floor or table, away from the phone), all in the selected pink. Use a dot radius of 0.006 m: the big screen draws dots with r < 0.02 as fine stencil paint, so the shape reads. POST through `/paint` as usual, in batches of 300 or fewer. A one-shot spray per hold, with a haptic.
- Draki's brands: openai.com, lingcode.dev, runware.ai, context.dev, boat.dev, trustedrouter.com, draki.ai.

![Big screen with stencils](img/projector-stencils.png)

## Rooms opened from a link (Context.dev)

Matt opens a room from an event's URL (a Luma page, say). The server reads the page through Context.dev's scrape API and creates an open pink room with the event's title and date, and the sponsors it links to become that room's stencils. The app needs nothing new: the room shows up in `paint-rooms`, and its QR is `https://network.con.rs/<slug>`.

## Stencil logos are often SVG (checked live, Dec 4)

All 7 Draki stencils are live at `GET /v1/rooms/draki-pink-hackathon/stencils`. Most come back as `image/svg+xml` even though the URL ends in `.png`. `UIImage(data:)` can't decode SVG, so check the Content-Type:
- `image/png` or `image/jpeg`: decode as usual.
- `image/svg+xml`: load it into an offscreen `WKWebView` (about 512×512, transparent background), then `takeSnapshot(with:)` gives you a UIImage. Rasterize once per logo and cache it. Then build the 48×48 alpha grid from that snapshot.

## Scrub mode (erase graffiti)

A **Spray / Scrub** toggle next to the spray button (sponge icon for Scrub). Scrubbing fades paint the more you rub, including logo stencils.

**When a scrub counts:** while the button is held in Scrub mode, every 100 ms raycast from the screen centre:
- The hit must be **within 0.45 m of the camera**. Otherwise show "Get closer" and send nothing.
- The phone must have **moved at least 1.5 cm** since the last sample, so it's a real scrubbing motion.
- Then queue a scrub `{x, y, z, r: 0.12, amount: 0.12}` at the hit point, in frame F like paint, and play a light haptic tick.
- Every 300 ms, `POST /v1/rooms/<slug>/scrub` with `{device, scrubs: [...]}`, up to 60 per call.

**Reading scrubs:** poll `GET /v1/rooms/<slug>/scrubs?since=<id>` every second. It returns `{scrubs: [{id, x, y, z, r, amount, upto}], next}`, up to 5000 per page.

**The wear rule (the same on the big screen, apply it exactly):** for each dot d and each scrub s with `d.id <= s.upto`, add `s.amount * max(0, 1 - distance(d, s) / s.r)` to the dot's wear. Draw the dot at opacity `1 - wear`; at `wear >= 1` it's gone. `upto` is the newest paint id when the scrub arrived, so paint sprayed later over a scrubbed spot is fresh. Apply each scrub to the dots you already have, and apply known scrubs to dots that arrive later. A spatial hash of 25 cm cells keeps this fast.

## Pink Finds (a hunt)

Once the phones have scanned about 20 m² of surfaces, the server hides gems on real surfaces: 8 to start, more as the scan grows, never within 1.5 m of the QR. About one in four is a sponsor's logo.

- **Poll** `GET /v1/rooms/<slug>/finds` every 3 s. It returns `{finds:[{ref, x,y,z, nx,ny,nz, kind:"gem"|"logo", domain, logo, foundBy, foundAt}], total, found}`, with positions and normals in frame F.
- **Render** each unfound find only when the camera is within 1.5 m, fading in between 1.5 m and 1.0 m. Draw it as a small glowing #FFBAFF gem (a spinning octahedron, about 8 cm) sitting on its surface, offset along its normal. For `kind: "logo"`, draw the `logo` image instead (the SVG handling is the same as for stencils). Hide found ones, or show them dimmed with `foundBy`.
- **Claim:** a tap whose raycast lands within 15 cm of a find sends `POST /v1/rooms/<slug>/finds/<ref>/claim {device, who?, x,y,z}`, where x,y,z is the camera position in F.
  - 200: a big haptic, a sparkle, and "You found it!"
  - 409 `{foundBy}`: "Already found by <name>"
  - 403: "Get closer"
- **Counter:** a small "Finds 3/8" in the corner, from `found`/`total`.
- **The big screen** shows unfound finds as a faint "?" and found ones with the finder's name, so the room can see where to look.

## Room colours (optional)

The big screen can paint the scanned room in its real colours, so a grey concrete pillar looks grey and a wood table looks brown. The server takes optional colours, and older builds that don't send them keep working.

**Points.** Each scan point may carry a 4th element, `0xRRGGBB`: `[x, y, z, rgb]`. For each point you send:
1. Take the point in world space (before converting to F) and project it into the current frame: `frame.camera.projectPoint(worldPoint, orientation: .landscapeRight, viewportSize: CGSize(width: CVPixelBufferGetWidth(img), height: CVPixelBufferGetHeight(img)))`, where `img = frame.capturedImage`. In `.landscapeRight` the captured image is in its native sensor orientation.
2. Skip the point if it lands outside the image.
3. Sample `capturedImage`, which is YCbCr 4:2:0 bi-planar: plane 0 is Y at full resolution, and plane 1 is interleaved CbCr at half resolution. Lock the base address and read
   - `Y = plane0[y * bpr0 + x]`
   - `Cb = plane1[(y/2) * bpr1 + (x/2)*2]`, `Cr = plane1[(y/2) * bpr1 + (x/2)*2 + 1]`
4. Convert with BT.601 full range:
   - `R = Y + 1.402 * (Cr - 128)`
   - `G = Y - 0.344136 * (Cb - 128) - 0.714136 * (Cr - 128)`
   - `B = Y + 1.772 * (Cb - 128)`
   - Clamp each to 0…255, then `rgb = R << 16 | G << 8 | B`.

**Planes.** Each plane may carry `color: 0xRRGGBB`. To get it, take about 16 points spread over the plane's extent (`planeAnchor.planeExtent` or its geometry vertices, transformed by `anchor.transform`), project and sample them as above, and average the samples that land inside the image. Send it with the plane. If none are visible, leave `color` out; the server keeps the last colour it had.

Cost: one pixel lookup per point, at most 300 a second. Do it on the same background queue as the scan POST.
