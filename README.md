# Meeting recorder for Omarchy

An [Omarchy](https://omarchy.org) bar button that records a meeting (your microphone and
the computer's sound) and turns it into a local transcript, with participants separated,
as a Markdown note. It drives [meeting-rec](https://github.com/snouhaud/meeting-rec):
nothing leaves the computer.

## Install

```bash
omarchy plugin add https://github.com/snouhaud/omarchy-meeting-rec --enable
```

Then click the button in the bar: if meeting-rec is not installed yet, the card offers
**Install meeting-rec** (installs `uv` if needed, then meeting-rec and its models,
about 200 MB, in a terminal).

## Use

| Bar | Click | Right click |
|---|---|---|
| 󰻃 ready | start recording | card |
| 󰻂 `12:34` recording (urgent color) | stop and transcribe | card |
| 󱄽 `45%` transcribing | card | card |
| 󰗖 last attempt failed | start again | card (shows the error) |

When the transcript is ready, a notification offers **Open**. The card also opens the
last transcript, the transcripts folder, and `meeting-rec doctor` (checks the microphone
and the recorded output).

The recording runs as a `systemd --user` unit (`meeting-rec`), so reloading the bar
does not stop it.

## Settings

In the bar settings: language (`fr`, `en`, `es`, `de`, or `auto`), number of participants
(0 = detected), and whether to separate participants. Output folder, names and word
corrections are meeting-rec settings: run `meeting-rec config`.

## Good practice

- Tell participants before recording.
- In the meeting app, pick the **default** speaker: meeting-rec records the default
  output, and warns in the card when an app plays elsewhere.
- Headphones give a cleaner transcript (no echo from the speakers).

## Tests

```bash
tests/run.sh
```

## License

MIT
