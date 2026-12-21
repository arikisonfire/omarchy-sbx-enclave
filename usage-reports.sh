#!/bin/bash
# Saves the user's choice about Docker's usage reports in sbxEnclave's
# allowUsageReports setting, or takes it back:
#
#   usage-reports.sh allow   # run sbx while its usage reports are on
#   usage-reports.sh ask     # remove the setting: ask again first
#
# The setting lives in ~/.config/omarchy/shell.json, on the widget's bar entry,
# or under widgetSettings when the widget sits in Bar Folder. Omarchy's own
# helper writes the file atomically and makes the shell reload it. Nothing
# here runs unless the user clicks Allow in the popup's notice, or Ask again
# in Setup.

set -euo pipefail

source omarchy-shell-config

PLUGIN_ID="io.github.arikisonfire.sbx-enclave"
FOLDER_ID="io.github.arikisonfire.bar-folder"

mode=${1:?allow or ask required}
[[ $mode == allow || $mode == ask ]] || fail "invalid mode: $mode"

# The lock Bar Folder's layout.sh and protect.sh take too: the config
# directory itself, so none of them overwrite each other and no lock file is
# created.
config_dir=$(dirname -- "$CONFIG_FILE")
mkdir -p -- "$config_dir"
exec {lock_fd}<"$config_dir"
flock -w 10 "$lock_fd" || fail "timed out waiting for another shell.json change"

# Without an entry for the widget there is nowhere to keep the choice; say so
# instead of reporting a choice that was never stored.
jq -e "$NORMALIZE
  | def entry_id: if type == \"object\" then (.id // \"\") else tostring end;
  [.bar.layout[] | arrays | .[]
    | select(entry_id == \$plugin
        or (entry_id == \$folder and type == \"object\" and ((.widgets // []) | index(\$plugin)) != null))]
  | length > 0
" --arg plugin "$PLUGIN_ID" --arg folder "$FOLDER_ID" "$(source_file)" >/dev/null \
  || fail "sbxEnclave has no entry in the bar layout of shell.json"

commit "$NORMALIZE
  | def entry_id: if type == \"object\" then (.id // \"\") else tostring end;
  def chosen: if \$allow then .allowUsageReports = true else del(.allowUsageReports) end;
  .bar.layout |= with_entries(.value |= map(
    if entry_id == \$plugin then
      (if type == \"object\" then . else {id: entry_id} end) | chosen
    elif entry_id == \$folder and type == \"object\" and ((.widgets // []) | index(\$plugin)) != null then
      .widgetSettings = ((.widgetSettings // {}) | .[\$plugin] = ((.[\$plugin] // {}) | chosen))
    else . end))
" --arg plugin "$PLUGIN_ID" --arg folder "$FOLDER_ID" \
  --argjson allow "$([[ $mode == allow ]] && echo true || echo false)"
