PREFIX ?= $(HOME)/.local
BINDIR := $(PREFIX)/bin

.PHONY: install uninstall

# Symlink, so edits in the repo apply immediately.
install:
	mkdir -p $(BINDIR)
	ln -sfn $(CURDIR)/diple $(BINDIR)/diple
	@command -v diple >/dev/null || echo "Note: $(BINDIR) is not on your PATH."

uninstall:
	rm -f $(BINDIR)/diple
