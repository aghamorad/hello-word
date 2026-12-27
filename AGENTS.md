# Hello, Word — engineering and QA

Native AppKit editor. Preserve the ten actual rooms, the author's document text and attributed formats, Persian/RTL and localized linked footnotes, existing visual art and local-only correction; keep recorded audio out of the standalone local-audio preview. Never use real manuscripts or personal music as fixtures. Do not start the installed app, access the owner's writings, play sound, request permissions or launch a foreground window during QA. Existing public 0.5 Apple-silicon preview and complete original private QA source remain distinct from this local-audio preview.

## Commands
- `python3 Scripts/check-harness.py` — offline drift and resource identity checks.
- `bash Tests/UpdatesQA/run.sh` — offline release notice and event routing.
- `bash Tests/EditorQA/run.sh` — isolated synthetic document/editor and local hash-pinned helper regression suite.
- `bash Tests/RenderQA/run.sh` — silent native lifecycle and offscreen room render probe.
- `swiftc -typecheck -warnings-as-errors -target arm64-apple-macos13.0 Sources/HelloWord/*.swift` — native source check.
- `zsh Scripts/build-app.sh arm64 --out-dir /absolute/fresh/output` — private package from committed exact inputs. Never replace prior or installed app.

Do not infer actual GUI idle CPU or memory profile from a hosted test. Read the local Lean Runtime & Live Performance Gate; compare matched synthetic before/after workload and distinguish process, child and target metrics. Keep AppKit window drag-region recomputation off the active writing canvas. Test failure and cancellation before release, verify exact extracted package, preserve personal data and actual artwork. Source checks are not a notarization, actual-device or accessibility gate.
