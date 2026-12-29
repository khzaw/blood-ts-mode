EMACS ?= emacs
CC ?= cc
BUILD_DIR := .build
GRAMMAR_REPO := https://github.com/anomalyco/tree-sitter-blood
GRAMMAR_DIR := $(BUILD_DIR)/tree-sitter-blood

UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
  SHLIB_EXT := dylib
else
  SHLIB_EXT := so
endif
GRAMMAR_LIB := $(BUILD_DIR)/libtree-sitter-blood.$(SHLIB_EXT)

.PHONY: all compile checkdoc grammar test clean

all: compile checkdoc test

compile:
	$(EMACS) --batch -L . \
	  --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile blood-ts-mode.el
	@rm -f blood-ts-mode.elc

checkdoc:
	$(EMACS) --batch -L . \
	  --eval '(progn (require (quote checkdoc)) (let ((checkdoc-diagnostic-buffer "*Warnings*")) (checkdoc-file "blood-ts-mode.el") (when (get-buffer "*Warnings*") (with-current-buffer "*Warnings*" (when (> (buffer-size) 0) (princ (buffer-string)) (kill-emacs 1))))))'

$(GRAMMAR_LIB):
	@mkdir -p $(BUILD_DIR)
	@if [ ! -d "$(GRAMMAR_DIR)" ]; then \
	  git clone --depth 1 "$(GRAMMAR_REPO)" "$(GRAMMAR_DIR)"; \
	fi
	$(CC) -shared -fPIC -O2 -I "$(GRAMMAR_DIR)/src" \
	  "$(GRAMMAR_DIR)/src/parser.c" "$(GRAMMAR_DIR)/src/scanner.c" \
	  -o "$(GRAMMAR_LIB)"

grammar: $(GRAMMAR_LIB)

test: $(GRAMMAR_LIB)
	$(EMACS) --batch -L . \
	  --eval '(setq treesit-extra-load-path (list "$(abspath $(BUILD_DIR))"))' \
	  -l blood-ts-mode-tests.el \
	  -f ert-run-tests-batch-and-exit

clean:
	rm -rf $(BUILD_DIR) *.elc
