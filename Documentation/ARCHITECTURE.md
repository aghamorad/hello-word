# How Hello, Word fits together

Hello, Word is a native AppKit application. There is no embedded browser, Electron runtime, web server or account layer. The visual worlds are drawn by the app, the editor is an `NSTextView`, the ambience uses `AVFoundation`, and documents use Apple's native text and RTF machinery.

## From launch to writing

1. `main.swift` starts `NSApplication` and installs `AppDelegate`.
2. `AppDelegate` constructs the native menu bar and opens `MainWindowController`.
3. `MainWindowController` creates one native window, configures full screen, and hosts `MainViewController`.
4. `MainViewController` layers `BackdropView`, the transparent `FocusTextView`, and the controls. It briefly presents the splash card, then returns focus to the editor.

## How a world changes

`WritingTheme` is the shared definition of a room: its colors, type, insertion color, spacing, control character, sound identity and music folder. When the room changes, `MainViewController` applies that definition to the editor and controls; `BackdropView` redraws the environment; `TypingAudioController` selects the matching key profile; and `MusicLibrary` finds the matching user track or bundled placeholder.

Most environments are code-drawn. Still, Typewriter, Midnight Library and Hell use compact original painterly backdrops rendered aspect-fill, with their interactive controls and writing surfaces remaining native AppKit layers above the art. This keeps the app relatively compact, lets the rooms fill any window, and allows Liquid Glass to remain genuinely transparent.

## How writing stays native

`FocusTextView` subclasses `NSTextView`, so selection, undo, Find, spelling, grammar, RTF links and the macOS text system continue to work. Its enclosing scroll view and text container are deliberately transparent. The themed in-world font chooser reads the system's installed font families without opening a separate native panel. The writing-width slider adjusts the text container and its maximum is capped per world so text cannot escape a depicted sheet, monitor or console.

`MainViewController` watches the current paragraph after edits. A strong Arabic-script character makes the paragraph RTL and right-aligned; Arabic-script runs receive an available Persian-capable font. English paragraphs remain LTR. Manual direction commands override the automatic choice.

## How correction works

There are two local correction layers:

- `CorrectionEngine` uses Apple's spelling and grammar services plus a conservative table of common errors.
- `HarperCorrectionService` invokes the bundled Harper command-line helper after a short pause, parses its JSON suggestions, and applies only a single unambiguous contextual replacement automatically.

Predominantly Persian paragraphs skip the English Harper pass. The helper runs as a local child process and receives only the paragraph being checked. The exact document revision, correction mode and original paragraph gate application; cancelled or superseded replies cannot edit the current buffer. Convert helper scalar offsets to the text system’s UTF-16 ranges, and preserve attributed spans/link anchors when applying a replacement.

## How footnotes work

Each footnote receives a stable internal number. The source marker and note label are attributed links with matching `helloword-footnote://` URLs. Clicking either link finds the opposite URL in the text storage and scrolls there.

The source paragraph decides localization. LTR sources use `Footnotes` and Western numerals. RTL sources use `پانویس`, Persian numerals, right alignment and a Persian-capable font. The stored URL retains Western digits so navigation stays language-independent.

## How sound stays small

`TypingAudioController` synthesizes short key events at runtime instead of shipping many audio samples. Return, space and ordinary keys can therefore differ without turning the app into a large sound library.

The ten ambient beds are compact AAC files. `MusicLibrary` checks the current world’s folder only when requested, off the UI thread, and falls back to the corresponding bundled track. Selection generation rejects late results. Typing variants load on demand and current-world artwork loads away from draw; unchanged themes do not restart playback or repaint. Existing audio and room assets are unchanged.

## Document lifecycle

Open and Save use native panels. Plain text and RTF are supported directly. Once a document has a URL, changes are autosaved after a delay by its session-owned serial I/O worker. Explicit save, Save As, Finder open and quit keep the original document identity until a successful operation or confirmed discard. The writer is warned about observed external file changes and the dirty text remains available. Pending work is invalidated on document/mode changes. A paused word-count burst takes one revisioned snapshot and counts off-main. An unnamed document is kept only in memory until the writer explicitly saves it. The application has no network sync or private document database.
