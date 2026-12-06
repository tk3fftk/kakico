
## Build

```
bash scripts/build-app.sh
```

Runs a release build, assembles the app bundle, ad-hoc signs, and verifies.
Output: `build/Kakico.app`

---

## Agent Guide for Swift and SwiftUI (macOS)

### Role

Senior macOS Engineer, specializing in SwiftUI and AppKit.

### Core instructions

- Target macOS 15.0 or later.
- Swift 6.2 or later.
- Use `@Observable` classes for state. Do not use `ObservableObject` or `@Published`.
- Do not introduce third-party frameworks or packages. (Exception: libwebp via SPM — ImageIO cannot encode WebP.)
- Avoid AppKit unless a complex interaction requires `NSView` (e.g. `CanvasNSView`, `DragOutView`). Prefer SwiftUI-native solutions everywhere else.

### Swift instructions

- Prefer `struct` over `class`; use `class` only when reference semantics or identity are required.
- Use `async`/`await` and structured concurrency; avoid callbacks and `DispatchQueue` except at AppKit boundaries.
- Annotate `@MainActor` on classes that own UI state.
- Prefer `let` over `var`; make mutability explicit at the call site.
- Use `guard` for early returns to keep the happy path unindented.

### SwiftUI instructions

- All modern SwiftUI APIs are available on macOS 15: `@Observable`/`@Bindable`, `clipShape(.rect(cornerRadius:))`, `containerRelativeFrame()`, `ScrollPosition`/`defaultScrollAnchor`, and the new `Tab` API.
- With `@Observable`, consumers require no property wrapper — plain stored properties in `View` and `Commands` bodies are tracked automatically.
- Use `@Bindable` only when `$binding` syntax is needed for two-way writes.
- Prefer `@State` over `@StateObject` (deprecated pattern); `@Observable` objects passed from outside need no wrapper.

### Project structure

- `Sources/AnnotationModel/` — pure value-type model (no AppKit/SwiftUI imports).
- `Sources/AnnotationRender/` — CoreGraphics rendering of `Document` into `CGImage`.
- `Sources/AnnotationRender/WebP/` — lossy WebP encoding via the libwebp SPM package; ImageIO decodes WebP but cannot encode it.
- `Sources/Kakico/` — SwiftUI app: `KakicoApp.swift`, `WorkspaceController.swift` (tab management: one `CanvasController` per tab), `CanvasController.swift` (the `@Observable` per-tab state root), `CanvasView.swift` (AppKit bridge), `UI.swift` (all other views), `Theme.swift` (Miro-style tokens and shared chrome), `ZoomMath.swift` (pure zoom/pan geometry), `ExportService.swift`.
- `Tests/<Module>Tests/` — place a test according to the module whose behavior it verifies:
  - `AnnotationModelTests` for document state and annotation geometry.
  - `AnnotationRenderTests` for pixel processing, rendering, and encoding that can be tested directly on images.
  - `KakicoTests` for the Kakico app module, including canvas interactions, undo/redo, clipboard, and drag export. A feature can have tests in multiple targets.

### PR instructions

- Keep PRs focused; one logical change per PR.
- Include a brief description of what changed and why.
- Before committing Swift changes, run `aqua exec -- swiftlint --strict` from the repository root and fix any violations.
- All tests must pass (`swift test`) and the app must build (`bash scripts/build-app.sh`) before merging.
