# rules/

Open only the files the task needs. `Tools/check-shell.py` holds every rule a
script can check; these files hold the rest.

- `project/product.md`: what must not change without the owner.
- `common/engineering.md`: what needs the owner first, git and release
  steps, platform facts the code cannot show.
- `common/verification.md`: what counts as proof.
- `roles/qa.md`: the owner's test list.

Feature designs are in `docs/*.md` (local, one per tool). New rules come
from a session only through `/update-revise-rules`.
