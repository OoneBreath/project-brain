<!-- project-brain:start -->
## Project memory

This workspace uses **Project Brain** (`.project-brain/` next to this file). At the start of a
session, read `.project-brain/index.compact` (small generated map of projects → topics → status),
unless the `brain-inject` hook already put it in this session's context. Open `index.md` (the full
source it is generated from) only if the compact is missing or older, or to edit it. Drill into
`.project-brain/projects/<name>/<topic>.md` only for detail you actually need.
Before redoing work, check the map — if a topic is marked done, ask before repeating it.
After finishing a unit of work, update the topic file and its one-line entry in the index.
<!-- project-brain:end -->
