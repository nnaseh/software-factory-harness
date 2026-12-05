---
name: design-review
description: Use when a built UI must be reviewed against its written spec or design brief.
---

# Design review

1. Compare the built UI with the written spec or brief. This review needs no baseline and no earlier screenshots.
2. Check hierarchy: one clear primary action per view, and the eye lands on the main content first.
3. Check spacing and typography: the same gap for the same relation, a small set of sizes and weights, text that stays readable at its line length.
4. Check colour and contrast: text and controls meet WCAG AA, and meaning never depends on colour alone.
5. Check every state a control or view has: default, hover, focus, active, disabled, loading, empty, error.
6. Check responsiveness at narrow, medium, and wide widths. Nothing clips, overlaps, or scrolls sideways.
7. Check accessibility: reach every control by keyboard, keep focus order logical with a visible focus ring, give inputs labels, respect reduced motion, and make targets at least 24 by 24 CSS pixels.
8. Back every finding and every pass with a screenshot path. A claim with no path is not a finding. Cite the path. Do not paste the image.
9. For each finding, name the spec line it breaks and the smallest change that fixes it.

A pass says what was checked, at which width and state, and where the screenshot is.
