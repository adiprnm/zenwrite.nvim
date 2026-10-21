NVIM ?= nvim

.PHONY: test fmt

test:
	$(NVIM) --headless --clean -u tests/minimal_init.lua -l tests/run.lua

fmt:
	stylua lua plugin tests
