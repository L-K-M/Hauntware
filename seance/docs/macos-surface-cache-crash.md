# macOS back buffer cache crash investigation

The December 1, 2026 crash in Séance 1.9.4 came from a local build with
Flutter 3.50.0: the report's engine UUID
`4C4C448B-5555-3144-A1CC-E842B9163F6E` is the arm64 slice of that
release's `FlutterMacOS.framework`, and the faulting instruction bytes
match it at the reported offset. The raster thread crashed reading
address zero:

```text
impeller::Canvas::SetupRenderPass (canvas.cc:1735)
impeller::RenderToTarget (dl_dispatcher.cc:1396)
EmbedderExternalViewEmbedder::SubmitFlutterView (embedder_external_view_embedder.cc:598)
```

Line 1735 is `color0.texture->GetSize()`: the render target reached
Impeller without a color attachment. No Séance code was on the stack. The
app had run for almost a day and was in the background. A `CVDisplayLink`
thread was exiting, which is consistent with a display change, but the
report does not show what changed the frame size.

## Root cause

`-[FlutterBackBufferCache removeSurfaceForSize:]` compares the request
with the first cached surface only, then returns the youngest idle surface
whatever its size. When the frame size goes A, B, A while the window
server still holds the first A surface, the cache ends up holding both
sizes, and the next request for A receives the B surface. Upstream
reports it on full-screen toggles, foregrounding, display hot-plug,
window drags and resizes.

The embedder wraps that surface's texture for a backing store of the
requested size. Impeller's `TextureMTL` then marks itself invalid (its
validation log is compiled out of release builds),
`RenderTarget::SetColorAttachment` drops the invalid attachment without a
message, and `Canvas::SetupRenderPass` dereferences the null texture of
the default attachment.

This is [flutter/flutter#185394](https://github.com/flutter/flutter/issues/185394).
Flutter's master fixes it in
[flutter/flutter#192522](https://github.com/flutter/flutter/pull/192522)
(`cf75578ba90`): the cache discards returned surfaces of another size,
and the embedder skips a layer whose wrapped texture is invalid instead
of crashing. No release up to 3.50.1 contains the fix. Flutter 3.47.2,
which CI pins, has the same cache and the same crash path.

## Guard

The controller's `+initialize` wraps the engine's
`removeSurfaceForSize:` once per process. A surface whose size differs
from the request is dropped and `nil` returned, so
`-[FlutterSurfaceManager surfaceForSize:]` allocates a surface of the
requested size. The cache hands out only idle surfaces, so the dropped
one is released right away. A surface of the requested size passes
through unchanged.

The upstream fix filters when surfaces are returned to the cache
instead, so its cache never holds two sizes. Checking the result needs
no access to the cache's private storage, and the upstream change
reports the same result for its earlier version that checked the
result. The two differ by one allocation: when the stale surface is the
cache's youngest idle surface and an older idle surface of the requested
size is cached too, the guard allocates where the upstream cache would
reuse the older one, which stays cached for later frames or ages out.

The app creates the controller before its first Flutter view, so the
guard is in place before any surface manager exists. Both classes are
private to the engine. The guard checks the method's type encodings
before installing itself, and if they changed it logs that it is not
installed and leaves the engine as shipped. The four products carry the
same guard in their controllers (Klabautermann's ledger,
`klabautermann/docs/SHARED.md`, and Poltergeist's `docs/PORTS.md` record
the copies).

Remove the guard once the Flutter that builds the apps contains
flutter/flutter#192522. `scripts/test-macos-surface-cache.sh
--stock-engine` passing against that engine is the signal.

## Verification and limits

`scripts/test-macos-surface-cache.sh` compiles the controller against
the cached Flutter release engine and runs the suite's shared fixture,
`../scripts/macos-surface-cache-fixture.m`. It drives the engine's own
`FlutterBackBufferCache` and `FlutterSurfaceManager` through the A, B, A
sequence and checks that the cache never hands out a surface of another
size, that the surface manager allocates the requested size instead, and
that an idle surface of the requested size is still reused. It starts no
Dart application, opens no window and needs no GPU. CI and release
builds run it for all four products.

`--stock-engine` runs the same checks without initializing the
controller. It fails on the bundled Flutter 3.47.2 engine for all four
products and on the Flutter 3.50.0 engine from the crash report, with
the cache handing a 50x50 surface to a 100x100 request.

The fixture reproduces the cache defect, not the whole crash. It presents
nothing, so the window server's hold on a surface is simulated with
Flutter's `isInUseOverride` test property. The embedder half of the
upstream fix is engine C++ and is not replicated: with the guard the
cache no longer hands out the mismatched surface, but another source of
an invalid wrapped texture would still crash. If the crash recurs, keep
the report and note any display, sleep or full-screen change just before
it.
