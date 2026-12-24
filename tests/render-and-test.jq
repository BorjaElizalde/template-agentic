# The checks of render-and-test.sh on a JSON file that do not fit on one line, one def each.

# $CLAUDE_PROJECT_DIR is text in the hook command, for Claude Code to expand.
def session_start_runs_task_sh: any(.hooks.SessionStart[];
  .matcher == "startup|resume" and any(.hooks[];
    .command == "bash \"$CLAUDE_PROJECT_DIR/.claude/skills/task/scripts/task.sh\" on-session-start"));

def subagent_start_names_the_changed_instructions: any(.hooks.SubagentStart[].hooks[];
  .command == "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/changed-instructions.sh\"");

def bash_guard_blocks_on_failure: any(.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[];
  (.command | endswith("/.claude/hooks/bash-guard.sh\"")) and .onFailure == "block");

def allows_gh_issue_create_list_view_comment_edit_only:
  [.permissions.allow[] | select(startswith("Bash(gh issue") or startswith("Bash(gh label"))] | sort
  == ["Bash(gh issue comment:*)", "Bash(gh issue create:*)", "Bash(gh issue edit:*)", "Bash(gh issue list:*)", "Bash(gh issue view:*)"];

def allows_python_and_python3_and_denies_neither:
  (["Bash(python:*)", "Bash(python3:*)"] - .permissions.allow == [])
  and all(.permissions.deny[]; startswith("Bash(python") | not);

def points_at_the_project_preset_only:
  keys == ["$schema", "description", "extends"]
  and .extends == ["github>BorjaElizalde/template-agentic//renovate/default"];

def extends_the_shared_rules_off_the_ci_files:
  .extends == ["github>BorjaElizalde/template-agentic//renovate/base"]
  and (.["github-actions"].ignorePaths
    | index(".github/workflows/gate.yaml") != null and index(".github/actions/gate/**") != null);

def extends_the_shared_rules_and_reads_the_jinja_workflows:
  .extends == ["github>BorjaElizalde/template-agentic//renovate/base"]
  and .["github-actions"] == {managerFilePatterns: ["template/.github/workflows/*.yaml.jinja"]};
