# From the agentic template: change the template, not this copy.
# The jq programs of guard.sh, one def each.
include "lib";
import "registry" as registry;

# The texts of the edit's practices, by level: {stop: [...], remind: [...]}.
def verdict($old_file; $rel; $kind):
  edit_context($old_file; $rel) as $ctx
  | [registry::practices($ctx; $kind)]
  | {stop: map(select(.level == "stop") | .text), remind: map(select(.level == "remind") | .text)};
