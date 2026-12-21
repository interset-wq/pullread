# Icon design sources (SVG)

Vector sources for all PullRead brand icons. Every size/background variant is
rendered losslessly from these SVGs; never post-process PNGs with pixel tools
such as Pillow, which would degrade quality.

Five styles: `book` (open book, default) / `page` (page as arrow) / `arrow`
(tearing a page into an arrow) / `converge` (converging pages into an arrow) /
`tray` (stacked pages into an arrow).

## Animated splash

`splash_animated.svg` is the animated brand splash source. Compile it into the
bundled Lottie JSON with svg2lottie 0.3.1:

```sh
npx svg2lottie@0.3.1 design/icons/splash_animated.svg \
  -o assets/lottie/splash.json --fps 60 --diagnostics --strict
```

Commit the regenerated `assets/lottie/splash.json`; do not hand-edit the Lottie
output. The animation uses solid fills and strokes because `svg2lottie` does not
preserve SVG `fill-rule="evenodd"` cutouts; the white lines assume the white
splash background.

The README displays `splash_animated.svg` directly. Browsers play its embedded
CSS animation when the SVG is loaded as an image; no raster preview is needed.
