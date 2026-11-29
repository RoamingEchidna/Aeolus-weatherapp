# Aeolus — Gesture Tutorial Reference

This document tracks all non-obvious gestures in the app for use in a future onboarding tutorial.

---

## Chart Gestures

### Scrolling
| Gesture | Action |
|---|---|
| Swipe left / right | Scroll the chart forward or backward in time |

### Cursor (Yellow Line)
| Gesture | Action |
|---|---|
| Long press anywhere on chart | Jump cursor to that time position |
| Drag cursor left / right | Move cursor to read values at a specific time |
| Drag cursor toward screen edge | Chart auto-scrolls in that direction while cursor follows |
| Double tap anywhere on chart | Reset cursor to current time |

### Zoom
| Gesture | Action |
|---|---|
| Two-finger pinch | Zoom the time axis in or out |
| Two-finger double tap | Reset zoom to default scale |

---

## Notes for Tutorial Implementation
- Cursor drag edge-scroll: the auto-scroll speed ramps up the closer the cursor gets to the screen edge
- Grid lines thin out as the user zooms out — only midnight and noon lines show at maximum zoom out
- The value readout at the bottom always reflects the time the cursor is pointing to

---

## Gestures Not Yet Implemented (Planned)
- Vertical scroll to support different screen sizes (see TODO)
