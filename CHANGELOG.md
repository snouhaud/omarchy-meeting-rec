# Changelog

## 0.1.1 — 2026-12-08

- First use on a new machine: when `meeting-rec` is not installed yet, the button now opens the card with **Install meeting-rec** instead of starting a recording that cannot run. The check goes through `sh`, since a missing program never reports an exit.
- The button follows the recording to the end on first use: the state file is watched again once `meeting-rec` has created its folder, and while it isn't, the widget asks `meeting-rec status` every few seconds. Before, it could stay on the red counter after the transcript was done.
- The notification's **Open** button works with meeting-rec from 2026-12-08 on (fixed in meeting-rec: the note was closed with the recording service).

## 0.1.0 — 2026-12-02

First version: start and stop a meeting recording from the Omarchy bar, follow the transcription and open the result. Drives the `meeting-rec` command and offers to install it and its models when missing.
