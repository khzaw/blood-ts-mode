# blood-ts-mode

Tree-sitter major mode for the [Blood](https://github.com/anomalyco/blood) programming language in GNU Emacs, backed by the official [`anomalyco/tree-sitter-blood`](https://github.com/anomalyco/tree-sitter-blood) grammar.

[Screenshots](#screenshots) · [Installation](#installation) · [Keybindings](#keybindings)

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

- `C-c C-c` runs `blood check` (`blood-ts-mode-check`).
- `C-c C-t` runs `blood test` (`blood-ts-mode-test`). Use `C-u` to pass extra arguments.
- `C-c C-f` runs the tests in the current file (`blood-ts-mode-test-file`).
- `C-c C-p` runs the enclosing test or the tests that reach the enclosing function (`blood-ts-mode-test-at-point`).
- `C-c C-l` runs `blood lint` (`blood-ts-mode-lint`).
- `C-c C-b` runs `blood build` (`blood-ts-mode-build`).
- `C-c C-r` runs `blood run` (`blood-ts-mode-run`).
- `C-c C-d` shows the signature and documentation at point with `blood show --sig --docs` (`blood-ts-mode-show-at-point`).
- `C-c C-g` browses `blood guide` topics (`blood-ts-mode-guide`).

Install [`markdown-mode`](https://github.com/jrblevin/markdown-mode) to read guides in `markdown-view-mode` with formatted headings and code blocks. Without it, guides open in `special-mode`. Both views are read-only.

## Customization

- `blood-ts-mode-indent-offset` sets the number of spaces per indentation level. The default is `4`.
- `blood-ts-mode-executable` sets the name or path of the Blood CLI. The default is `"blood"`.
- `blood-ts-mode-lsp-command` sets the command Eglot uses to start the language server. The default, `nil`, runs `blood-ts-mode-executable` with the argument `lsp`.
- `blood-ts-mode-grammar-repository` sets the grammar’s Git URL. The default is `"https://github.com/anomalyco/tree-sitter-blood"`.

## Screenshots

### `blood-ts-mode`

![Tree-sitter highlighting for Blood functions, doc comments, and contracts in Emacs](.github/screenshots/blood-ts-mode.png)

### ElDoc

![ElDoc showing documentation for std.Malformed below the source buffer](.github/screenshots/eldoc.png)

### `blood lint`

![Lint advice highlighting the Summary struct and suggesting a Copy annotation](.github/screenshots/blood%20lint.png)

### `blood run`

![The Blood showcase program printing a report and JSON in the compilation buffer](.github/screenshots/blood%20run.png)

### `blood test`

![Test results showing all four tests passing](.github/screenshots/blood%20test.png)

### `blood build`

![A successful release build with binary size and build time](.github/screenshots/blood%20build.png)

### Blood guides

![The packages guide with a highlighted package.blood manifest in Markdown view](.github/screenshots/blood%20guides.png)

## Development

```sh
make compile   # strict byte-compile
make checkdoc  # checkdoc verification
make test      # builds tree-sitter-blood into .build/ and runs ERT tests
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
