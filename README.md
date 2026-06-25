# Cursor Use of Claude Chrome Extension

I find Claude Chrome's extension to be much more powerful than Cursor's current browser integration. Especially if I need to debug something that requires being logged in to a system that uses SSO for example. This repository will allow you to use Claude's Chrome extension from Cursor against the currently selected tab in your already-open default browser. I created this so that I could take advantage of Claude's Chrome extension from Cursor: Cursor calls a local helper script, the script activates the existing default Chromium browser session, opens the Claude side panel, sends a prompt, reads Claude's final response through macOS Accessibility, and returns that response to Cursor so Cursor can continue coding or editing files.

## Why?

It is useful and I wanted to test out sakana fugu ultra.

## Easiest install method

Clone this repo, cd to the directory, and ask a coding harness to install it. Maybe just ask it to install the Cursor Command.

## Example usage

Open the relevant page in your default browser and make sure it is the currently selected tab. Then ask Cursor to use the Claude Chrome extension.

Then prompt in Cursor:

```
/use-claude-extension to analyze the the logs for the current run of the do_something job. And make suggestions to improve the @do_something.py job.
```

The Cursor agent will then activate your system browser and in the currently open tab use the Claude Chrome extension. Cursor will wait for the response from the Claude Chrome extension using the script included in this repository.

## Why this exists

Cursor is excellent at editing code in a repository, but sometimes the information needed to make the right code change only exists in an authenticated browser session.

This project lets a Cursor agent ask Claude's Chrome extension to inspect the **currently selected browser tab**, then brings Claude's answer back into Cursor so the agent can use that information to modify code.

It intentionally does **not** use `claude --chrome`, Playwright, or a newly launched browser. It uses your existing default browser window, current tab, installed Claude Chrome extension, and logged-in browser session.

## What it does

1. Resolves your macOS default browser.
2. Activates the existing browser window.
3. Uses the currently selected tab.
4. Opens the Claude Chrome extension side panel.
5. Sends a prompt from Cursor to Claude in the browser.
6. Waits for Claude's final response.
7. Reads the response through macOS Accessibility.
8. Returns the response to Cursor so Cursor can continue the coding task.

## Repository layout

```text
.
├── README.md
├── claude-current-tab.zsh
└── cursor/
    ├── install.sh
    ├── bin/
    │   └── claude-current-tab.zsh
    ├── rules/
    │   └── use-claude-chrome-extension.mdc
    └── commands/
        └── use-claude-extension.md
```

### Included files

- `claude-current-tab.zsh` — the original helper script.
- `cursor/bin/claude-current-tab.zsh` — bundled helper script used by the installer.
- `cursor/rules/use-claude-chrome-extension.mdc` — Global Cursor rule that teaches Cursor when and how to use this workflow.
- `cursor/commands/use-claude-extension.md` — optional Cursor slash command, available as `/use-claude-extension` after installation.
- `cursor/install.sh` — one-step installer for the helper command, Global Cursor rule, and slash command.

The Cursor rule and slash command both invoke this helper command after install:

```bash
~/.local/bin/claude-current-tab
```

## Requirements

- macOS.
- Cursor.
- A Chromium-compatible default system browser, such as Brave Browser or Google Chrome.
- The Claude Chrome extension installed in that default browser/profile.
- The Claude extension shortcut for toggling the side panel must be available. In the tested setup, the extension command is `toggle-side-panel` and is bound to `Cmd+E`.
- The browser tab you want Claude to analyze must already be the currently selected tab in the default browser.
- The local helper script must be executable.

Safari and Firefox cannot host the Claude Chrome extension, so they cannot be used for this workflow.

## Quick install

From the root of this repository:

```bash
./cursor/install.sh
```

The installer is safe to re-run. It installs:

```text
~/.local/bin/claude-current-tab
~/.cursor/rules/use-claude-chrome-extension.mdc
~/.cursor/commands/use-claude-extension.md
```

Then reload or restart Cursor so it picks up the new rule and command.

Verify the helper can read your current default-browser tab:

```bash
~/.local/bin/claude-current-tab --print-context
```

You should see JSON containing the default browser, bundle id, active tab URL, and active tab title.

## Manual install

If you prefer not to use `install.sh`, install the pieces manually.

### 1. Install the helper command

From the root of this repository:

```bash
chmod +x cursor/bin/claude-current-tab.zsh
mkdir -p ~/.local/bin
ln -sf "$(pwd)/cursor/bin/claude-current-tab.zsh" ~/.local/bin/claude-current-tab
```

Make sure `~/.local/bin` is on your `PATH`. If needed, add this to your shell profile:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Verify:

```bash
~/.local/bin/claude-current-tab --print-context
```

### 2. Install the Global Cursor rule

```bash
mkdir -p ~/.cursor/rules
cp cursor/rules/use-claude-chrome-extension.mdc ~/.cursor/rules/
```

### 3. Install the Cursor slash command

```bash
mkdir -p ~/.cursor/commands
cp cursor/commands/use-claude-extension.md ~/.cursor/commands/
```

After installing the rule and command, reload or restart Cursor.

The slash command should be available in Cursor chat as:

```text
/use-claude-extension
```

## Important setup note: macOS permissions

Because this workflow controls the existing browser UI and reads the Claude side panel through macOS Accessibility, you must grant the required macOS permissions.

Open:

```text
System Settings
  → Privacy & Security
  → Accessibility
```

Enable Accessibility access for every app that may run the helper script:

- **Cursor** — required when a Cursor agent runs the workflow.
- **Terminal**, **iTerm**, **Warp**, or any other terminal app you use to run the helper manually.
- Any separate local agent or harness app that may launch the script.

macOS may also show Automation prompts asking whether Cursor or your terminal can control `System Events` and your browser. Allow those prompts.

If you use debug screenshots with `--debug-screenshots`, also open:

```text
System Settings
  → Privacy & Security
  → Screen Recording
```

Enable Screen Recording for the app running the helper, such as Cursor or Terminal.

If the workflow opens the Claude side panel but fails to type into it, or if it sends a prompt but cannot read the response, the most likely cause is missing Accessibility permission for the app that launched the helper.

## How to use it from Cursor

Expected workflow:

1. You open the relevant page in the currently selected tab of your default browser.
2. Cursor sees your request to use the Claude Chrome extension.
3. Cursor runs:

   ```bash
   ~/.local/bin/claude-current-tab --response-only "<task for Claude Chrome extension>"
   ```

4. The helper activates the existing default browser and opens the Claude side panel for the current tab.
5. Claude analyzes the browser-only context using your logged-in browser session.
6. The helper waits for Claude's final answer and returns it to Cursor.
7. Cursor summarizes the findings, inspects the relevant repo files, and makes any necessary code or script changes.

## Recommended prompt shape

For complex debugging tasks, use a prompt like this:

```text
Use the Claude Chrome extension on the currently selected logs tab. Analyze why the job is crashing. Return a concise implementation-focused report with:
- observed evidence from the logs
- likely root cause
- exact repo files/functions/scripts Cursor should inspect
- recommended code changes
- any uncertainty

Then use the response to make the necessary changes in this repo.
```

The installed Global Cursor rule uses this general prompt shape when delegating browser analysis to Claude:

```text
You are being used from Cursor. Analyze the currently selected browser tab using the Claude Chrome extension and my logged-in browser session. Return a concise, implementation-focused report with: observed evidence, likely root cause, exact files/functions/scripts Cursor should inspect or modify, recommended code change, and any uncertainty. Do not make code changes yourself unless asked in the browser; Cursor will apply code changes after reading your answer.

Task: <user task>
```

## Helper usage

### Print the current browser-tab context

```bash
~/.local/bin/claude-current-tab --print-context
```

### Send a prompt and return only Claude's answer

```bash
~/.local/bin/claude-current-tab --response-only \
  "Analyze the currently selected tab and summarize the actionable findings."
```

### Send a prompt and return JSON metadata

```bash
~/.local/bin/claude-current-tab --wait-response \
  "Analyze the currently selected tab and summarize the actionable findings."
```

### Debug with screenshots

```bash
~/.local/bin/claude-current-tab --response-only --debug-screenshots \
  --screenshot-dir /tmp/claude-current-tab-debug \
  "Analyze the currently selected tab."
```

Screenshots are for visual debugging only. Long or scrolling Claude responses are read through macOS Accessibility from the Claude side panel, not by screenshot OCR.

## Rule vs slash command vs MCP

Recommended integration order:

1. **Global Cursor rule** — best immediate integration. It lets Cursor automatically know what to do when you ask it to use the Claude Chrome extension, current browser tab, default browser session, logged-in browser accounts.
2. **Slash command** — useful manual helper. Use `/use-claude-extension` when you want to explicitly trigger this workflow.
3. **MCP tool** — best long-term if you want Cursor to see this as a formal named tool, such as `ask_claude_chrome_extension_current_tab`. This requires more setup but gives cleaner tool-style behavior.

## Notes and limitations

- The default browser must be Chromium-compatible and have the Claude Chrome extension installed.
- The workflow uses the currently selected browser tab. Make sure the tab you want Claude to analyze is selected before asking Cursor to use the extension.
- This does not open a new browser and does not use `claude --chrome`.
- Long or scrolling Claude responses are read through macOS Accessibility from the Claude side panel, not by screenshot OCR.
- If Claude asks for browser-side permission, approve it in the browser and then tell Cursor to continue.
- `--response-only` is best when Cursor needs to consume Claude's answer and continue coding.
- By default, response waiting is unlimited so long browser analyses are not cut off. If you want a finite cap, pass `--response-timeout <seconds>` explicitly.
- `--wait-response` returns JSON metadata, including the active tab URL/title, along with the Claude response.
