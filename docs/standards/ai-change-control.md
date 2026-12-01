
AI Change Control
Before running any AI-generated script:

Verify referenced files exist.
List files created.
List files modified.
List files deleted.
Show expected directory structure.
Show expected git status.
Syntax check script.
Review script contents.
Verify current git status.
Review generated changes before commit.

Validation Rules
Validation commands must directly prove the stated test.

Validation must not depend on:

output colours
formatting assumptions
output truncation
fragile grep patterns
If a validation command fails to directly prove a claim, the validation step remains open.
