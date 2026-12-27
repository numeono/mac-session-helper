# Icon source

The current mark is an open shackle above three password dots. The menu bar draws it as a monochrome macOS template. The two apps use the same blue tile and the same geometry.

[SessionMark.swift](../Shared/SessionMark.swift) defines the shape. [Icon.swift](../scripts/Icon.swift) draws the tile and renders each target size directly with Core Graphics. Run `scripts/make-icon.sh` on macOS to regenerate the transparent 1024-pixel PNG and the 10-size ICNS file. Both are original project artwork under the repository license.
