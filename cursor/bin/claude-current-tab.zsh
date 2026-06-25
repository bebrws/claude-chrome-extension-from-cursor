#!/usr/bin/env zsh
# claude-current-tab.zsh
# -----------------------------------------------------------------------------
# Drive the "Claude" Chrome/Chromium extension against the CURRENTLY SELECTED
# TAB of the user's DEFAULT SYSTEM BROWSER. No new browser is launched, and
# `claude --chrome` is never used. The existing logged-in session is reused.
#
# Flow:
#   1. Resolve the default browser via NSWorkspace (URLForApplicationToOpenURL).
#   2. Confirm it is a Chromium browser that can host the Claude extension.
#   3. (default) Leave the current tab untouched -- OR optionally point the
#      current tab at --url / open --new-tab in the SAME window/session.
#   4. Read the active tab's URL + title (the context Claude will act on).
#   5. Activate the browser and open the Claude side panel (toggle-side-panel,
#      bound to Cmd+E by the extension).
#   6. Paste the Cursor agent's task into the side panel and (optionally) submit.
#
# The Claude extension has `activeTab`/`tabs`/`scripting` permissions, so once
# its side panel is open it reads the active tab itself. Our only job is to make
# the right tab active and hand Claude the instruction.
# -----------------------------------------------------------------------------

set -euo pipefail

# ----------------------------- defaults / args -------------------------------
URL=""
NEW_TAB=0
DO_OPEN=1          # send Cmd+E to open the Claude side panel
ASSUME_OPEN=0      # panel already open -> skip the toggle (avoids closing it)
DO_SEND=1          # press Return to submit after pasting
PRINT_CONTEXT=0    # just print the active tab context, do nothing else
DRY_RUN=0          # resolve + read + plan, but perform no UI actions
OPEN_DELAY="0.8"   # seconds to wait after opening the panel before pasting
WAIT_RESPONSE=0
RESPONSE_TIMEOUT=0      # 0 / none / unlimited means wait indefinitely
RESPONSE_POLL="1"
RESPONSE_ONLY=0
RESPONSE_TEXT=""
DEBUG_SCREENSHOTS=0
SCREENSHOT_DIR=""
SCREENSHOT_SEQ=1
PROMPT=""

usage() {
  cat <<'EOF'
Usage:
  claude-current-tab.zsh [options] [TASK...]
  echo "TASK" | claude-current-tab.zsh [options]

Targets the Claude extension against the CURRENT tab of your DEFAULT browser.

Options:
  --url <url>       Point the current tab at <url> first (same window/session).
  --new-tab        With --url, open a new tab in the SAME window instead of
                   navigating the current one.
  --assume-open    The Claude side panel is already open; don't toggle it.
  --no-open        Don't open/toggle the panel (just focus + type).
  --no-send        Paste the task but don't press Return (review before sending).
  --print-context  Print the active tab's URL/title as JSON and exit (no actions,
                   does not steal focus).
  --dry-run        Resolve browser + read tab + show the plan, but do nothing.
  --open-delay <s> Seconds to wait after opening the panel (default 0.8).
  --wait-response Wait for Claude's final response and include it in output JSON.
  --response-timeout <s|none|unlimited>
                   Max seconds to wait for --wait-response. Default is unlimited.
                   Use 0, none, or unlimited to wait indefinitely.
  --response-poll <s>
                   Poll interval for --wait-response (default 1).
  --response-only Wait for Claude's response and print only the response text.
  --debug-screenshots
                   Capture screenshots at key UI-automation checkpoints.
  --screenshot-dir <dir>
                   Directory for --debug-screenshots output.
  -h, --help       This help.

Examples:
  # Use whatever tab is selected right now:
  claude-current-tab.zsh "Summarize this page and find the broken link."

  # Switch the current tab, then ask Claude about it:
  claude-current-tab.zsh --url https://example.com "Test the login form."

  # Just tell Cursor what tab is active:
  claude-current-tab.zsh --print-context
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url)         URL="${2:?--url needs a value}"; shift 2;;
    --new-tab)     NEW_TAB=1; shift;;
    --assume-open) ASSUME_OPEN=1; shift;;
    --no-open)     DO_OPEN=0; shift;;
    --no-send)     DO_SEND=0; shift;;
    --print-context) PRINT_CONTEXT=1; shift;;
    --dry-run)     DRY_RUN=1; shift;;
    --open-delay)  OPEN_DELAY="${2:?--open-delay needs a value}"; shift 2;;
    --wait-response) WAIT_RESPONSE=1; shift;;
    --response-timeout) RESPONSE_TIMEOUT="${2:?--response-timeout needs a value}"; shift 2;;
    --response-poll) RESPONSE_POLL="${2:?--response-poll needs a value}"; shift 2;;
    --response-only) WAIT_RESPONSE=1; RESPONSE_ONLY=1; shift;;
    --debug-screenshots) DEBUG_SCREENSHOTS=1; shift;;
    --screenshot-dir) SCREENSHOT_DIR="${2:?--screenshot-dir needs a value}"; shift 2;;
    -h|--help)     usage; exit 0;;
    --)            shift; PROMPT="${PROMPT:+$PROMPT }$*"; break;;
    -*)            echo "Unknown option: $1" >&2; usage >&2; exit 2;;
    *)             PROMPT="${PROMPT:+$PROMPT }$1"; shift;;
  esac
done

# Prompt can also arrive on stdin (handy for long / multiline tasks from Cursor).
if [[ -z "$PROMPT" && ! -t 0 && $PRINT_CONTEXT -eq 0 ]]; then
  PROMPT="$(cat)"
fi

die() { echo "claude-current-tab: $*" >&2; exit 1; }

# ------------------- 1. resolve the DEFAULT browser --------------------------
# Uses the same NSWorkspace API the user cited; returns "bundleId|posixPath".
resolve_default_browser() {
  osascript <<'OSA'
use framework "Cocoa"
use scripting additions
property NSWorkspace : a reference to current application's NSWorkspace
property NSURL : a reference to current application's NSURL
property NSBundle : a reference to current application's NSBundle
set theURL to NSURL's URLWithString:"http://example.com"
set appURLObj to (NSWorkspace's sharedWorkspace()'s URLForApplicationToOpenURL:theURL)
if appURLObj is missing value then return "|"
set b to NSBundle's bundleWithURL:appURLObj
set bid to ""
try
  set bid to (b's bundleIdentifier() as text)
end try
return bid & "|" & (appURLObj's |path|() as text)
OSA
}

BROWSER_INFO="$(resolve_default_browser)"
BUNDLE_ID="${BROWSER_INFO%%|*}"
APP_PATH="${BROWSER_INFO#*|}"
[[ -n "$BUNDLE_ID" || -n "$APP_PATH" ]] || die "could not resolve the default browser"

# Map bundle id -> the name used by the Chromium AppleScript dictionary.
case "$BUNDLE_ID" in
  com.google.Chrome)         APP_NAME="Google Chrome";;
  com.google.Chrome.canary)  APP_NAME="Google Chrome Canary";;
  com.brave.Browser)         APP_NAME="Brave Browser";;
  com.brave.Browser.beta)    APP_NAME="Brave Browser Beta";;
  com.brave.Browser.nightly) APP_NAME="Brave Browser Nightly";;
  com.microsoft.edgemac)     APP_NAME="Microsoft Edge";;
  com.vivaldi.Vivaldi)       APP_NAME="Vivaldi";;
  org.chromium.Chromium)     APP_NAME="Chromium";;
  company.thebrowser.Browser) APP_NAME="Arc";;   # Arc dict differs; best-effort
  *)
    # Fallback: derive from the .app bundle name.
    APP_NAME="${APP_PATH:t:r}"
    case "$BUNDLE_ID" in
      *Safari*|com.apple.Safari) die "default browser is Safari, which cannot host the Claude (Chrome) extension. Set a Chromium browser (Chrome/Brave/Edge/Arc) as default.";;
      org.mozilla.firefox*)      die "default browser is Firefox, which cannot host the Claude (Chrome) extension. Set a Chromium browser as default.";;
    esac
    ;;
esac

# AppleScript must see the browser app name as a literal at compile time for
# Chromium-specific terms such as "active tab" and "front window". We still
# resolve the app dynamically from the system default browser; this escaped name
# is only used to generate the AppleScript literal target.
AS_APP_NAME="${APP_NAME//\\/\\\\}"
AS_APP_NAME="${AS_APP_NAME//\"/\\\"}"

# ------------------- 2. read the CURRENT tab (non-disruptive) -----------------
# Reading does NOT activate the browser, so --print-context won't steal focus.
read_active_tab() {  # prints "url\ttitle"
  osascript <<OSA
using terms from application "$AS_APP_NAME"
  tell application "$AS_APP_NAME"
    if (count of windows) is 0 then return "ERR_NO_WINDOWS"
    set t to active tab of front window
    return (URL of t) & "	" & (title of t)
  end tell
end using terms from
OSA
}

TAB_RAW="$(read_active_tab || true)"
[[ "$TAB_RAW" == "ERR_NO_WINDOWS" ]] && die "$APP_NAME has no open windows."
CUR_URL="${TAB_RAW%%$'\t'*}"
CUR_TITLE="${TAB_RAW#*$'\t'}"

json_escape() { printf '%s' "$1" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'; }

take_screenshot() {
  [[ $DEBUG_SCREENSHOTS -eq 1 ]] || return 0
  if [[ -z "$SCREENSHOT_DIR" ]]; then
    SCREENSHOT_DIR="${TMPDIR:-/tmp}/claude-current-tab-$(date +%Y%m%d-%H%M%S)"
  fi
  mkdir -p "$SCREENSHOT_DIR"
  local raw_label="${1:-checkpoint}"
  local label
  label="$(printf '%s' "$raw_label" | tr -c 'A-Za-z0-9_.-' '_')"
  local path="$SCREENSHOT_DIR/$(printf '%02d' "$SCREENSHOT_SEQ")-$label.png"
  local sc="${SCREENSHOT_BIN:-/usr/sbin/screencapture}"
  if [[ ! -x "$sc" ]]; then
    echo "screenshot skipped: screencapture not found" >&2
    return 0
  fi
  if "$sc" -x "$path"; then
    echo "screenshot: $path" >&2
    SCREENSHOT_SEQ=$((SCREENSHOT_SEQ + 1))
  else
    echo "screenshot failed: $path" >&2
  fi
}

print_context() {
  printf '{\n'
  printf '  "default_browser": %s,\n' "$(json_escape "$APP_NAME")"
  printf '  "bundle_id": %s,\n'       "$(json_escape "$BUNDLE_ID")"
  printf '  "active_tab_url": %s,\n'  "$(json_escape "$CUR_URL")"
  printf '  "active_tab_title": %s' "$(json_escape "$CUR_TITLE")"
  if [[ -n "${RESPONSE_TEXT:-}" ]]; then
    printf ',\n  "claude_response": %s' "$(json_escape "$RESPONSE_TEXT")"
  fi
  if [[ $DEBUG_SCREENSHOTS -eq 1 && -n "${SCREENSHOT_DIR:-}" ]]; then
    printf ',\n  "screenshot_dir": %s' "$(json_escape "$SCREENSHOT_DIR")"
  fi
  printf '\n}\n'
}

if [[ $PRINT_CONTEXT -eq 1 ]]; then
  print_context
  exit 0
fi

# ------------------- 3. (optional) point the tab somewhere -------------------
navigate_tab() {  # argv: url, newTab(0/1)
  osascript - "$URL" "$NEW_TAB" <<OSA
using terms from application "$AS_APP_NAME"
  on run argv
    set theURL to item 1 of argv
    set newTab to (item 2 of argv) is "1"
    tell application "$AS_APP_NAME"
      activate
      if (count of windows) is 0 then make new window
      if newTab then
        tell front window to make new tab with properties {URL:theURL}
      else
        set URL of active tab of front window to theURL
      end if
    end tell
  end run
end using terms from
OSA
}

# ------------------- 4. activate + open Claude side panel --------------------
activate_browser() {
  osascript <<OSA
using terms from application "$AS_APP_NAME"
  tell application "$AS_APP_NAME" to activate
end using terms from
OSA
}

claude_side_panel_is_open() {
  osascript <<OSA 2>/dev/null || echo "0"
on run
  tell application "System Events"
    set p to first application process whose name is "$AS_APP_NAME"
    repeat with wi from 1 to (count of windows of p)
      set found to my findClaudeWebArea(window wi of p, 0)
      if found is not missing value then return "1"
    end repeat
  end tell
  return "0"
end run

on findClaudeWebArea(e, depth)
  if depth > 14 then return missing value
  tell application "System Events"
    set r to ""
    set n to ""
    try
      set r to role of e as text
    end try
    try
      set n to name of e as text
    end try
    if r is "AXWebArea" then
      if n contains "Claude" then return e
      return missing value
    end if
    if r is "AXTabGroup" then return missing value
    set kids to {}
    try
      set kids to UI elements of e
    on error
      return missing value
    end try
    repeat with k in kids
      set found to my findClaudeWebArea(k, depth + 1)
      if found is not missing value then return found
    end repeat
  end tell
  return missing value
end findClaudeWebArea
OSA
}

open_side_panel() {  # Cmd+E == extension's toggle-side-panel command
  osascript <<'OSA'
tell application "System Events"
  delay 0.15
  key code 14 using {command down}  -- key code 14 = "e"
end tell
OSA
}

ensure_side_panel_open() {
  if [[ "$(claude_side_panel_is_open | tail -1)" == "1" ]]; then
    return 0
  fi
  open_side_panel
  sleep "$OPEN_DELAY"
  if [[ "$(claude_side_panel_is_open | tail -1)" != "1" ]]; then
    die "Claude side panel did not open in $APP_NAME. Check that the Claude extension shortcut is bound to Cmd+E."
  fi
}

focus_claude_prompt() {
  # The side panel opens, but its prompt box does not reliably receive focus.
  # Find the extension's AXWebArea ("Claude for Chrome") and focus its AXTextArea
  # before pasting. We prune normal page AXWebAreas and tab strips so this stays
  # fast even with a large active webpage / many open tabs.
  osascript <<OSA
on run
  tell application "System Events"
    set p to first application process whose name is "$AS_APP_NAME"
    set targetArea to missing value
    repeat with wi from 1 to (count of windows of p)
      set found to my findClaudeWebArea(window wi of p, 0)
      if found is not missing value then
        set targetArea to found
        exit repeat
      end if
    end repeat
    if targetArea is missing value then error "Claude side panel web area not found. Is the side panel open?"

    set inputEl to my findPromptInput(targetArea, 0)
    if inputEl is missing value then error "Claude prompt text area not found."

    try
      set focused of inputEl to true
    end try
    try
      perform action "AXPress" of inputEl
    end try
    try
      click inputEl
    end try
    delay 0.15
  end tell
end run

on findClaudeWebArea(e, depth)
  if depth > 14 then return missing value
  tell application "System Events"
    set r to ""
    set n to ""
    try
      set r to role of e as text
    end try
    try
      set n to name of e as text
    end try
    if r is "AXWebArea" then
      if n contains "Claude" then return e
      return missing value -- do not descend into the active web page DOM
    end if
    if r is "AXTabGroup" then return missing value -- skip huge tab strip subtree

    set kids to {}
    try
      set kids to UI elements of e
    on error
      return missing value
    end try
    repeat with k in kids
      set found to my findClaudeWebArea(k, depth + 1)
      if found is not missing value then return found
    end repeat
  end tell
  return missing value
end findClaudeWebArea

on findPromptInput(e, depth)
  if depth > 20 then return missing value
  tell application "System Events"
    set r to ""
    set v to ""
    set d to ""
    try
      set r to role of e as text
    end try
    try
      set v to value of e as text
    end try
    try
      set d to description of e as text
    end try

    -- Claude's composer currently exposes as AXTextArea. AXTextField is included
    -- as a future/browser fallback.
    if r is "AXTextArea" or r is "AXTextField" then return e

    set kids to {}
    try
      set kids to UI elements of e
    on error
      return missing value
    end try
    repeat with k in kids
      set found to my findPromptInput(k, depth + 1)
      if found is not missing value then return found
    end repeat
  end tell
  return missing value
end findPromptInput
OSA
}

paste_and_send() {  # argv: doSend(0/1)
  # Clipboard paste is far more robust than `keystroke` for long/multiline/UTF-8.
  local prev; prev="$(pbpaste 2>/dev/null || true)"
  printf '%s' "$PROMPT" | pbcopy

  focus_claude_prompt
  take_screenshot "focused-claude-prompt"

  osascript - "$DO_SEND" <<'OSA'
on run argv
  set doSend to (item 1 of argv) is "1"
  tell application "System Events"
    delay 0.2
    keystroke "a" using {command down}   -- replace any stale draft in composer
    delay 0.1
    keystroke "v" using {command down}   -- paste task into the focused input
    delay 0.2
    if doSend then
      key code 36                          -- Return = submit (Shift+Return = newline)
    end if
  end tell
end run
OSA
  take_screenshot "after-paste-or-send"

  # Restore the user's prior clipboard shortly after.
  ( sleep 0.5; printf '%s' "$prev" | pbcopy ) >/dev/null 2>&1 &!
}

collect_claude_static_text_values() {
  # Returns AXStaticText values from the Claude side panel, separated by ASCII RS
  # (0x1e). It intentionally prunes the active page's AXWebArea and the tab strip.
  osascript <<OSA
on run
  tell application "System Events"
    set p to first application process whose name is "$AS_APP_NAME"
    set targetArea to missing value
    repeat with wi from 1 to (count of windows of p)
      set found to my findClaudeWebArea(window wi of p, 0)
      if found is not missing value then
        set targetArea to found
        exit repeat
      end if
    end repeat
    if targetArea is missing value then return ""
    return my collectStaticTextValues(targetArea, 0, 24)
  end tell
end run

on findClaudeWebArea(e, depth)
  if depth > 14 then return missing value
  tell application "System Events"
    set r to ""
    set n to ""
    try
      set r to role of e as text
    end try
    try
      set n to name of e as text
    end try
    if r is "AXWebArea" then
      if n contains "Claude" then return e
      return missing value
    end if
    if r is "AXTabGroup" then return missing value
    set kids to {}
    try
      set kids to UI elements of e
    on error
      return missing value
    end try
    repeat with k in kids
      set found to my findClaudeWebArea(k, depth + 1)
      if found is not missing value then return found
    end repeat
  end tell
  return missing value
end findClaudeWebArea

on collectStaticTextValues(e, depth, maxDepth)
  if depth > maxDepth then return ""
  set sep to character id 30
  set out to ""
  tell application "System Events"
    set r to ""
    set v to ""
    try
      set r to role of e as text
    end try
    try
      set v to value of e as text
    end try
    if r is "AXStaticText" then set out to out & v & sep
    set kids to {}
    try
      set kids to UI elements of e
    on error
      return out
    end try
    repeat with k in kids
      set out to out & my collectStaticTextValues(k, depth + 1, maxDepth)
    end repeat
  end tell
  return out
end collectStaticTextValues
OSA
}

claude_ready_for_next_message() {
  # The composer button exposes as "Send message" when generation is complete.
  osascript <<OSA 2>/dev/null || echo "0"
on run
  tell application "System Events"
    set p to first application process whose name is "$AS_APP_NAME"
    set targetArea to missing value
    repeat with wi from 1 to (count of windows of p)
      set found to my findClaudeWebArea(window wi of p, 0)
      if found is not missing value then
        set targetArea to found
        exit repeat
      end if
    end repeat
    if targetArea is missing value then return "0"
    if my hasSendButton(targetArea, 0) then return "1"
  end tell
  return "0"
end run

on findClaudeWebArea(e, depth)
  if depth > 14 then return missing value
  tell application "System Events"
    set r to ""
    set n to ""
    try
      set r to role of e as text
    end try
    try
      set n to name of e as text
    end try
    if r is "AXWebArea" then
      if n contains "Claude" then return e
      return missing value
    end if
    if r is "AXTabGroup" then return missing value
    set kids to {}
    try
      set kids to UI elements of e
    on error
      return missing value
    end try
    repeat with k in kids
      set found to my findClaudeWebArea(k, depth + 1)
      if found is not missing value then return found
    end repeat
  end tell
  return missing value
end findClaudeWebArea

on hasSendButton(e, depth)
  if depth > 24 then return false
  tell application "System Events"
    set r to ""
    set d to ""
    try
      set r to role of e as text
    end try
    try
      set d to description of e as text
    end try
    if r is "AXButton" and d is "Send message" then return true
    set kids to {}
    try
      set kids to UI elements of e
    on error
      return false
    end try
    repeat with k in kids
      if my hasSendButton(k, depth + 1) then return true
    end repeat
  end tell
  return false
end hasSendButton
OSA
}

read_claude_response_once() {
  local snapshot
  snapshot="$(collect_claude_static_text_values || true)"
  printf '%s' "$snapshot" | CLAUDE_CURSOR_PROMPT="$PROMPT" python3 -c '
import os, re, sys
sep = chr(30)
data = sys.stdin.read()
prompt = os.environ.get("CLAUDE_CURSOR_PROMPT", "").strip()
vals = [v.replace("\r", "\n").strip() for v in data.split(sep)]
vals = [v for v in vals if v]

def norm(s):
    return re.sub(r"\s+", " ", s.strip())

np = norm(prompt)
start = -1
for i, v in enumerate(vals):
    nv = norm(v)
    if np and (nv == np or np in nv or (len(nv) > 40 and nv in np)):
        start = i

if start < 0:
    # If the exact prompt has not appeared in the side panel yet, do not guess.
    sys.exit(0)

chunks = []
for v in vals[start + 1:]:
    nv = norm(v)
    if nv == "Reply to Claude" or nv.startswith("Claude is AI and can make mistakes"):
        break
    if re.fullmatch(r"\d+\s+steps?", nv):
        continue
    if nv == np:
        continue
    chunks.append(v)

print("\n".join(chunks).strip())
'
}

response_timeout_is_unlimited() {
  case "${RESPONSE_TIMEOUT:l}" in
    0|none|unlimited|infinite|inf) return 0 ;;
    *) return 1 ;;
  esac
}

wait_for_claude_response() {
  local resp=""

  if response_timeout_is_unlimited; then
    while true; do
      resp="$(read_claude_response_once || true)"
      if [[ -n "$resp" && "$(claude_ready_for_next_message | tail -1)" == "1" ]]; then
        RESPONSE_TEXT="$resp"
        take_screenshot "response-complete"
        return 0
      fi
      sleep "$RESPONSE_POLL"
    done
  fi

  if ! [[ "$RESPONSE_TIMEOUT" =~ '^[0-9]+$' ]]; then
    die "invalid --response-timeout '${RESPONSE_TIMEOUT}'. Use seconds, 0, none, or unlimited."
  fi

  local deadline=$((SECONDS + RESPONSE_TIMEOUT))
  while (( SECONDS < deadline )); do
    resp="$(read_claude_response_once || true)"
    if [[ -n "$resp" && "$(claude_ready_for_next_message | tail -1)" == "1" ]]; then
      RESPONSE_TEXT="$resp"
      take_screenshot "response-complete"
      return 0
    fi
    sleep "$RESPONSE_POLL"
  done

  resp="$(read_claude_response_once || true)"
  if [[ -n "$resp" ]]; then
    RESPONSE_TEXT="$resp"
    take_screenshot "response-timeout-partial"
    echo "claude-current-tab: warning: response timed out after ${RESPONSE_TIMEOUT}s; returning partial response" >&2
    return 0
  fi
  die "timed out waiting for Claude response after ${RESPONSE_TIMEOUT}s"
}

# ------------------- orchestrate --------------------------------------------
if [[ $DRY_RUN -eq 1 ]]; then
  echo "DRY RUN -- no UI actions performed."
  print_context
  echo "plan:"
  [[ -n "$URL" ]] && echo "  - navigate current tab -> $URL (new-tab=$NEW_TAB)" || echo "  - keep current tab (no navigation)"
  [[ $DO_OPEN -eq 1 && $ASSUME_OPEN -eq 0 ]] && echo "  - activate $APP_NAME, ensure Claude side panel is open (Cmd+E only if needed)" || echo "  - skip panel open"
  if [[ -n "$PROMPT" ]]; then
    echo "  - paste task ($(printf '%s' "$PROMPT" | wc -c | tr -d ' ') bytes), send=$DO_SEND"
    if [[ $WAIT_RESPONSE -eq 1 && $DO_SEND -eq 1 ]]; then
      if response_timeout_is_unlimited; then
        echo "  - wait for Claude response (timeout=unlimited, poll=${RESPONSE_POLL}s)"
      else
        echo "  - wait for Claude response (timeout=${RESPONSE_TIMEOUT}s, poll=${RESPONSE_POLL}s)"
      fi
    fi
  else
    echo "  - no task provided (would only open the panel)"
  fi
  exit 0
fi

# 3. navigate if requested, then re-read the tab we'll act on
if [[ -n "$URL" ]]; then
  navigate_tab
  sleep 0.8
  TAB_RAW="$(read_active_tab || true)"
  CUR_URL="${TAB_RAW%%$'\t'*}"
  CUR_TITLE="${TAB_RAW#*$'\t'}"
fi

# 4. bring the browser forward (so keystrokes land in it) and open the panel
activate_browser
take_screenshot "browser-activated"
if [[ $DO_OPEN -eq 1 && $ASSUME_OPEN -eq 0 ]]; then
  ensure_side_panel_open
  take_screenshot "claude-side-panel-open"
elif [[ $ASSUME_OPEN -eq 1 ]]; then
  take_screenshot "assume-side-panel-open"
fi

# 5. hand Claude the task
if [[ -n "$PROMPT" ]]; then
  paste_and_send
  if [[ $WAIT_RESPONSE -eq 1 && $DO_SEND -eq 1 ]]; then
    wait_for_claude_response
  fi
fi

# 6. report the context Cursor just acted on
if [[ $RESPONSE_ONLY -eq 1 ]]; then
  printf '%s\n' "$RESPONSE_TEXT"
else
  print_context
fi
