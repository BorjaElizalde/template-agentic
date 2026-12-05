# From the agentic template: change the template, not this copy.
# The jq programs of task.sh, each a def named after the function or the command that runs it.
import "pr-checks" as checks {search: "../../../hooks"};

def blockers: [.blockedBy.nodes[] | select(.state == "OPEN") | "#\(.number)"] | select(. != []) | join(", ");

def parked: select(any(.labels[]; .name == "backlog"))
  | [.comments[].body | select(startswith("Parked:")) | sub("^Parked: *"; "")] | last // "no reason given";

# A parent is a problem that spans a workspace's repositories: it lacks this repository's label,
# and its sub-issues hold its work, one per repository. Outside a workspace, $label is empty and
# no issue is a parent.
def parent($label):
  select($label != "" and all(.labels[]; .name != $label) and .subIssuesSummary.total > 0)
  | "a parent: start its sub-issues";

def issue_holds($label):
  "issue \(.number) is " + (parent($label), "blocked by " + blockers, "parked: " + parked);

# A sub-issue of a listed issue is a piece of that issue's stack, which the issue's task builds or
# starts.
def backlog_lines($tasks):
  map(.number) as $listed
  | [sort_by(.number)[] | select(.number | IN($tasks[]) | not) | select(.parent.number | IN($listed[]) | not)
    | [parked] as $parked | ($parked + ["blocked by " + blockers]) as $holds
    | {heading: (if $parked != [] then "Parked" elif $holds != [] then "Blocked" else "Ready" end),
      line: (["#\(.number) \(.title)", ($holds | select(. != []) | join("; "))] | join(": "))}]
  | ("Ready", "Blocked", "Parked") as $heading | map(select(.heading == $heading) | .line)
  | select(. != []) | "\($heading):", .[];

# $other joined in the way Claude Code joins its settings files.
def merge($other): reduce ($other | to_entries[]) as {key: $key, value: $value} (.;
  .[$key] |= if type == "object" then merge($value) elif type == "array" then . + $value else $value end);

def session_settings($mode; $memory; $project):
  .autoMemoryDirectory = $memory | if $mode == "design" then del(.hooks.Stop) end | merge($project);

def pr_line:
  if length == 0 then "no PR" else .[0]
  | "PR #\(.number) \(if .isDraft then "draft" else .state | ascii_downcase end), \(checks::verdict)"
  end;

# The marks, in the order the bar and the table list them: a PR ready for the owner to merge, a
# session that waits for the owner's answer, a task stalled, whose next move is the main session's,
# and a task running.
def rank: {"🟢": 0, "💬": 1, "🛑": 2, "⏳": 3}[.mark];
def legend: "🟢 PR ready to merge · 💬 your answer · 🛑 stalled · ⏳ running";

def tasks: sort_by(rank, .issue);
def need: map(select(.mark != "⏳")) | length;
def number_with(one; many): "\(.) \(if . == 1 then one else many end)";

def bar:
  tasks | [group_by(rank)[] | "\(.[0].mark) \(map(.name) | join(", "))"]
    + ["\(need | number_with("needs"; "need")) you"]
  | join(" · ");

# The table's rows: each task, then the pieces of its stack, indented. A task comes first when it
# or one of its pieces needs the owner.
def rows: map(.issue) as $issues | . as $all
  | [.[] | select(.task | IN($issues[]) | not) | . as $task
    | [$task] + ([$all[] | select(.task == $task.issue) | .name |= "  " + .] | sort_by(.issue))]
  | sort_by((map(rank) | min), .[0].issue) | add // [];

def pad($width): . + " " * ($width - length);
def cell: pad(8);
def table: (map(.name | length) | max + 2) as $names
  | map(.label = (.name | pad($names)) + .title) | (map(.label | length) | max + 3) as $width
  | " " * $width + (["plan", "build", "review", "merge"] | map(cell) | join("") | sub(" +$"; "")),
    (.[] | (.label | pad($width)) + ("✓" | cell) * .steps + .mark);

def reply:
  need as $need
  | if $need == 0 then "Nothing needs you. \(length | number_with("task is"; "tasks are")) running."
    else "\($need | number_with("thing needs"; "things need")) you." end,
    (select(. != []) | "", (rows | table), "", legend);
