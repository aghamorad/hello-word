# Document identity, correction spans, and lazy room runtime

## Root Cause
Window-close handling alone did not protect other quit/open paths, Save As could bind a different URL before a write succeeded, and outstanding work could edit the wrong document. Whole paragraph replacement changed attributed links; a full document word count was run on each key. Startup materialized every sound profile and draw could load art or retain all rooms; background dragging enlarged the render work. Earlier packaging removed an old candidate before proving the build; the advisory updater could report an invalid release as current/new.

## Detection
Run offline `bash Tests/EditorQA/run.sh`, `bash Tests/RenderQA/run.sh`, `bash Tests/UpdatesQA/run.sh` and `python3 Scripts/check-harness.py`. Test with invented text, quiet audio stubs, offscreen exact pixels, actual hash-pinned local helper, fake network and disposable files; no real user content. Repeat with matched large documents, same room assets and counters. Check exact extracted package separately.

## Prevention and remaining gates
Own autosave and correction by document identity/revision/mode; preserve text attributes, link destinations, and dirty buffer on failure. Coalesce expensive work, lazy active-world media and artwork, reject obsolete selection completions, no per-render file access or background full-window drag region. The build must preserve reviewed output until a verified fresh candidate exists. Real audio output, actual installed-app performance, live accessibility/IME/fullscreen, very large RTF serialization latency, non-cooperating file writers and notarized release remain unverified. Do not equate synthetic timings or matching room pixels with a full native acceptance.
