include .claude/agentic.mk

.PHONY: gate render
gate: ## Render the template the way a project gets it, then check it and run every suite in tests/ against it.
	@bash tests/render-and-test.sh

OWNED := --exclude /rules/repository/ --exclude /settings.local.json --exclude /settings.project.json

# An unchanged file keeps its time, because changed-instructions.sh names each rule newer than the session.
render: ## Make .claude/ and .github/workflows/ match a render of the working tree, except the paths this repository owns.
	@. .claude/agentic.conf && tmp="$$(mktemp -d)" && trap 'rm -rf "$$tmp"' EXIT && \
	  mkdir "$$tmp/src" && tar --exclude .git -cf - . | tar -xf - -C "$$tmp/src" && \
	  uvx --quiet copier copy --quiet --defaults --data "issues_repo=$$ISSUES_REPO" \
	    --data "worktree_root=$$WORKTREE_ROOT" --data "deploy_workflow=$$DEPLOY_WORKFLOW" \
	    --data "agent_merges=$${AGENT_MERGES:-false}" \
	    "$$tmp/src" "$$tmp/out" && \
	  rsync -a --no-times --checksum --delete $(OWNED) "$$tmp/out/.claude/" .claude/ && \
	  rsync -a --delete --exclude /build.yaml "$$tmp/out/.github/workflows/" .github/workflows/
