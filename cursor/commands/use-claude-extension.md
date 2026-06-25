# use-claude-extension

Use the Claude Chrome extension against the currently selected tab of the existing default system browser, retrieve Claude's final response, then continue working in Cursor.

Run this command, replacing `<task>` with the task I provide:

```bash
~/.local/bin/claude-current-tab --response-only "You are being used from Cursor. Analyze the currently selected browser tab using the Claude Chrome extension and my logged-in browser session. Return a concise, implementation-focused report with: observed evidence, likely root cause, exact files/functions/scripts Cursor should inspect or modify, recommended code change, and any uncertainty. Do not make code changes yourself unless asked in the browser; Cursor will apply code changes after reading your answer. Task: <task>"
```

Then use Claude's response to inspect and modify the relevant files in Cursor.
