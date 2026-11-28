include .claude/agentic.mk

.PHONY: gate render
gate: ## Render the template the way a project gets it, then run every rendered suite.
	@bash tests/render-and-test.sh

# .gitattributes unmarks the tracked paths that render excludes, so that GitHub shows their changes.
OWNED := --exclude /memory/ --exclude /agent-memory/ --exclude /settings.local.json --exclude /settings.project.json

render: ## Make .claude/ and .github/workflows/ match a render of the working tree, except the paths this repository owns.
	@. .claude/agentic.conf && tmp="$$(mktemp -d)" && trap 'rm -rf "$$tmp"' EXIT && \
	  mkdir "$$tmp/src" && tar --exclude .git -cf - . | tar -xf - -C "$$tmp/src" && \
	  uvx --quiet copier copy --quiet --defaults --data "issues_repo=$$ISSUES_REPO" \
	    --data "worktree_root=$$WORKTREE_ROOT" --data "deploy_workflow=$$DEPLOY_WORKFLOW" \
	    --data "agent_merges=$${AGENT_MERGES:-false}" \
	    "$$tmp/src" "$$tmp/out" && \
	  rsync -a --delete $(OWNED) "$$tmp/out/.claude/" .claude/ && \
	  rsync -a --delete --exclude /build.yaml "$$tmp/out/.github/workflows/" .github/workflows/
