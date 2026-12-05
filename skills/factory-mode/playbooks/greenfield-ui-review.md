# Greenfield UI review

Use this when `proof/baseline/` is missing or empty, so there is nothing to compare against. When it holds files, use [visual-parity.md](visual-parity.md) instead.

1. Name the screen and read its spec or design brief. The brief is the reference.
2. Capture fresh screenshots of the running screen at desktop and phone widths, including empty, loading, error and focus states. Save them under `proof/` and cite the paths. Do not paste them.
3. Go through each item against the brief and attach at least one screenshot path to it:
   - hierarchy: the main action and heading read first
   - spacing: one rhythm, no cramped or floating blocks
   - type: sizes, weights and line lengths follow the brief
   - colour and contrast: text and controls stay readable
   - states: hover, focus, disabled, empty, loading and error exist
   - responsiveness: nothing overflows or overlaps at phone width
   - accessibility: labels, focus order, keyboard use, alt text
4. Hold each item to the brief first. Where the brief is silent: text meets WCAG AA contrast, meaning never rests on colour alone, every control is reachable by keyboard with a visible focus ring, and targets are at least 24 by 24 CSS pixels.
5. Record each finding in the review file as `[id] <page or path> <what is wrong, the screenshot path, the fix you want>`. An item with no screenshot is unchecked, not passed. Say so.
6. A deviation from the brief that a person would notice is a failure. Taste goes under Notes.
