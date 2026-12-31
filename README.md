# blood-ts-mode

Tree-sitter major mode for the [Blood](https://github.com/anomalyco/blood) programming language in GNU Emacs, backed by the official [`anomalyco/tree-sitter-blood`](https://github.com/anomalyco/tree-sitter-blood) grammar.

## Features

- **4-level Tree-sitter syntax highlighting** (`treesit-font-lock-level`):
  - `///` doc comments and `//` line comments
  - All Blood keywords, visibility (`pub`, `priv`), ownership/concurrency modifiers (`linear`, `mut`, `move`, `view`, `provide`, `scope`, `fork`, `race`, etc.), and effect/contract clauses (`needs`, `fails`, `requires`, `ensures`, `where`)
  - Nested string interpolation (`$name`, `${expr}` with full syntax highlighting inside `${...}`), escapes, `$$`, raw strings (`r#"..."#`), block strings (`"""..."""`), byte/C strings (`b"..."`, `c"..."`)
  - `@derive` attributes, `@#hash` pins, `.Some`/`.None` implicit variants, `r#` raw identifiers, `buf`/`simd` builtins, and `package.blood` / `workspace.blood` manifests
- **Tree-sitter indentation** (4 spaces by default; preserves whitespace inside multiline block/raw strings)
- **Structural navigation, Imenu & Outline**: dotted item names (`Point.new`), `impl Trait for Type`, `test`/`prop`, `service`, `layer`, `bundle`, `namespace`, plus Emacs 30+ `treesit-thing-settings`
- **Eglot (`blood lsp`) & `project.el` integration**: automatically registers `blood lsp` and uses the enclosing `workspace.blood`, or else `package.blood`, as the project root
- **Blood CLI commands & `compilation-mode` error jumping** (`next-error` / `M-g n`)

## Requirements

- **GNU Emacs 29.1+** built with Tree-sitter **ABI 15+** (the official `tree-sitter-blood` parser targets ABI 15)
- A C compiler (e.g. `clang` or `gcc`) to compile the grammar once
- Optional: [`blood`](https://github.com/anomalyco/blood) CLI on `PATH` for `blood lsp` and interactive CLI commands

## Installation

### `use-package` (Emacs 30+ built-in `:vc`)

```elisp
(use-package blood-ts-mode
  :vc (:url "https://github.com/khzaw/blood-ts-mode"
       :rev :newest)
  :mode "\\.blood\\'")
```

### `package-vc-install` (Emacs 29+)

```elisp
(package-vc-install "https://github.com/khzaw/blood-ts-mode")
```

### `straight.el`

```elisp
(use-package blood-ts-mode
  :straight (:host github :repo "khzaw/blood-ts-mode")
  :mode "\\.blood\\'")
```

### `elpaca`

```elisp
(use-package blood-ts-mode
  :ensure (:host github :repo "khzaw/blood-ts-mode")
  :mode "\\.blood\\'")
```

## Installing the Tree-sitter Grammar

`blood-ts-mode` registers `https://github.com/anomalyco/tree-sitter-blood` in `treesit-language-source-alist`. Run once inside Emacs:

```text
M-x blood-ts-mode-install-grammar
```

(Or `M-x treesit-install-language-grammar RET blood RET`.)

To use a fork or pin a revision, add your own `blood` entry to `treesit-language-source-alist`; it takes precedence.

## Language Server (`blood lsp`)

`blood-ts-mode` automatically registers `blood lsp` with `eglot`. To start Eglot automatically in Blood buffers:

```elisp
(add-hook 'blood-ts-mode-hook #'eglot-ensure)
```

## Keybindings

| Key | Command | Action |
| --- | --- | --- |
| `C-c C-c` | `blood-ts-mode-check` | Run `blood check` |
| `C-c C-t` | `blood-ts-mode-test` | Run `blood test` (`C-u` for extra args) |
| `C-c C-f` | `blood-ts-mode-test-file` | Run `blood test` on the current file |
| `C-c C-p` | `blood-ts-mode-test-at-point` | Run the enclosing test, or the tests that reach the enclosing function |
| `C-c C-l` | `blood-ts-mode-lint` | Run `blood lint` |
| `C-c C-b` | `blood-ts-mode-build` | Run `blood build` |
| `C-c C-r` | `blood-ts-mode-run` | Run `blood run` |
| `C-c C-d` | `blood-ts-mode-show-at-point` | Display `blood show --sig --docs` |
| `C-c C-g` | `blood-ts-mode-guide` | Browse `blood guide` topics |

Install [`markdown-mode`](https://github.com/jrblevin/markdown-mode) to read guides in `markdown-view-mode` with formatted headings and code blocks. Without it, guides open in `special-mode`. Both views are read-only.

## Customization

| Variable | Default | Description |
| --- | --- | --- |
| `blood-ts-mode-indent-offset` | `4` | Spaces per indentation level |
| `blood-ts-mode-executable` | `"blood"` | Path or name of the `blood` CLI, also used for the language server |
| `blood-ts-mode-lsp-command` | `nil` | Command passed to Eglot; `nil` runs `blood-ts-mode-executable` with `lsp` |
| `blood-ts-mode-grammar-repository` | `"https://github.com/anomalyco/tree-sitter-blood"` | Grammar Git URL |

## Development

```sh
make compile   # strict byte-compile
make checkdoc  # checkdoc verification
make test      # builds tree-sitter-blood into .build/ and runs ERT tests
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
