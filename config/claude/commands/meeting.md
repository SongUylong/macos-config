---
description: Redo the notes and PDF for a recorded meeting (latest by default)
---
Meeting folders are in `~/Documents/Meetings/`. Pick the one I named: $ARGUMENTS
If I named none, use the newest folder.

- If it still has `mic.m4a` or `sys.m4a`, run `~/.config/skhd/meeting.sh --process "<folder>"`.
- If it only has `transcript.txt`, write the minutes from the transcript yourself in the same shape as `notes.md` (title, summary, key points, decisions, action items table, open questions, timeline), save them as `notes.md`, and build the PDF with pandoc and `~/.config/skhd/meeting-notes.typ` the way `meeting.sh` does.
- Ask before sending anything to Telegram again.

Tell me the title, where the PDF is, and anything in the transcript that looked unreliable.
