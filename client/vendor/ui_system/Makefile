# ui_system: a Lustre component library and its playground.

.PHONY: dev serve css css-check css-watch test format check

# Playground on http://localhost:1234 with live reload. css-watch rebundles
# the stylesheet when a .css file under src/ changes.
dev: css
	$(MAKE) -j2 css-watch serve

serve:
	gleam run -m lustre/dev start playground

css:
	gleam run -m build_css

css-check:
	gleam run -m build_css -- --check

css-watch:
	@touch build/.css-stamp; while true; do \
	  if [ -n "$$(find src -name '*.css' -newer build/.css-stamp -print -quit)" ]; then \
	    touch build/.css-stamp; gleam run -m build_css >/dev/null && echo "css rebuilt"; \
	  fi; sleep 1; done

test:
	gleam test

format:
	gleam format src test dev

check: css-check test
	gleam format --check src test dev
