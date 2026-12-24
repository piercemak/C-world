# BirdBrain Display

An original all-caps display family for BirdBrain. Lowercase input maps to capitals. Each of the three weights includes 91 kerning pairs and 265 mapped characters. Use these cuts for short headlines and numbers. Body copy and controls stay in the existing UI faces.

Open playground.html in a browser. Choose a weight, edit the wording, try a color pair and adjust size, horizontal scale, tracking and line height. Fit text sizes the longest line to the available width. The width control scales the preview horizontally. The font files themselves are static.

## Editing and rebuilding

Each SVG master is named for its Unicode code point. For example, u0051.svg is Q. Keep one path, the y-axis flip, and the data-width attribute. The outlines use a baseline at zero and a cap height of 720 units. The builder adds sidebearings, assembles accents and derives three weights from the base artwork.

Run these commands from this directory with Python 3 and the dependencies listed in requirements.txt.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python build.py
```

In the CWorld repository you can check coverage and install the default cut after building.

```sh
.venv/bin/python check.py ../../frontend/src/components/perch/catalog.json
cp build/BirdBrainDisplay-Black.ttf ../../frontend/public/perch/
cp build/BirdBrainDisplay-Black.woff2 ../../frontend/public/fonts/
```

The Apple targets bundle the perch folder. Only the browser uses the WOFF2 file. The installed PostScript name is BirdBrainDisplay-Black. Rebuild and refresh the clients to see edits.
