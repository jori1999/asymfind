# asymfind

Multi-language static analysis toolkit with a declarative pattern DSL.
Scan source trees, extract symbols (functions, classes, variables, calls, imports), build call graphs and dependency graphs, export to DOT, and search file content — all from the command line or a REPL.

## Quick start

```sh
cd /home/jorias/asymfind

# Scan a project
sbcl --load run.lisp scan /path/to/project

# Launch the interactive TUI
sbcl --load run.lisp tui

# Search file content
sbcl --load run.lisp search "some-pattern"

# List symbols in the database
sbcl --load run.lisp symbols

# Show call graph
sbcl --load run.lisp dot-call --out graph.dot
```

From the REPL:

```lisp
(ql:quickload :asymfind)
(asymfind/api:make-fresh-database)
(asymfind/api:scan-project "/path/to/project")
(asymfind/api:find-symbol* "main")
```

## Directory structure

```
asymfind/
├── README.md            ← this file
├── asymfind.asd          ← ASDF system definition
├── run.lisp             ← CLI entry point (sbcl --load run.lisp)
├── src/
│   ├── package.lisp        → 13 package definitions
│   ├── conditions.lisp     → error/condition types
│   ├── language-defs.lisp  → defpattern, deflanguage, 25 languages
│   ├── parser-protocol.lisp→ generic parse interface
│   ├── regex-parser.lisp   → regex-based parser + comment stripping
│   ├── database.lisp       → in-memory symbol database
│   ├── cache.lisp          → file-mod-time cache
│   ├── persistence.lisp    → save/load database to disk
│   ├── graph.lisp          → directed graph data structure
│   ├── dot-export.lisp     → Graphviz DOT export
│   ├── display.lisp        → ASCII graph, dep tree, content search
│   ├── tui.lisp            → interactive text UI
│   └── api.lisp            → top-level API + CLI main
├── tests/
│   └── tests.lisp          → 22 self-contained tests
└── bin/                    → reserved for future scripts/symlinks
```

## CLI usage

All commands are run through `run.lisp`:

```sh
sbcl --load run.lisp <command> [options]
```

| Command         | Description                            |
|-----------------|----------------------------------------|
| `scan <dir>`    | Recursively scan a project directory   |
| `symbols`       | List all symbols in the database       |
| `symbols --kind function` | Filter by kind             |
| `find <name>`   | Look up symbols by name                |
| `callers <name>`| Show who calls a given function        |
| `deps <file>`   | Show dependencies of a file            |
| `dot-call`      | Export call graph as DOT               |
| `dot-call --out file.dot` | Write DOT to file           |
| `dot-dep`       | Export dependency graph as DOT         |
| `dot-dep --out file.dot` | Write DOT to file           |
| `search <regex>`| Search file content by regex           |
| `save <path>`   | Save database to a file                |
| `load <path>`   | Restore database from a file           |
| `tui`           | Start interactive menu                 |
| `help`          | Show this help message                 |

## Language support

| Language        | Extensions                        | Inherits from  |
|-----------------|-----------------------------------|----------------|
| C               | `.c`                              | —              |
| C header        | `.h`                              | C              |
| C++             | `.cpp` `.cc` `.cxx` `.hh` `.hpp` `.hxx` `*.c++` | C    |
| Python          | `.py` `.pyw`                      | —              |
| Java            | `.java`                           | —              |
| JavaScript      | `.js` `.mjs` `.cjs`               | —              |
| TypeScript      | `.ts`                             | JavaScript     |
| JSX             | `.jsx`                            | JavaScript     |
| TSX             | `.tsx`                            | TypeScript     |
| Go              | `.go`                             | —              |
| Rust            | `.rs`                             | —              |
| Ruby            | `.rb` `.rake` `.gemspec`          | —              |
| Common Lisp     | `.lisp` `.lsp` `.cl` `.asd` `.fasl` | —            |
| Shell           | `.sh` `.bash` `.zsh` `.ksh`       | —              |
| Perl            | `.pl` `.pm`                       | —              |
| OCaml           | `.ml` `.mli`                      | —              |
| Scheme          | `.scm` `.ss`                      | —              |
| Emacs Lisp      | `.el`                             | —              |
| Scala           | `.scala`                          | —              |
| Kotlin          | `.kt` `.kts`                      | —              |
| Swift           | `.swift`                          | —              |
| Lua             | `.lua`                            | —              |
| Elixir          | `.ex` `.exs`                      | —              |
| Haskell         | `.hs` `.lhs`                      | —              |

The parser skips hidden directories, `node_modules`, `__pycache__`, `.git`,
`target`, `build`, `dist`, `_build`, `.stack-work`, and similar noise.

## Pattern DSL

Languages are defined declaratively with the `deflanguage` macro.

### Basic language definition

```lisp
(deflanguage "python"
    (:extensions ("py" "pyw")
     :line-comment "#"
     :block-comment ("\"\"\"" . "\"\"\""))
  (:kind :function :regex "^def\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :class    :regex "^class\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^([\\w_]+)\\s*=" :group 1)
  (:kind :import   :regex "^import\\s+([\\w_.]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))
```

Each `(:kind ... :regex ... :group N)` clause defines a pattern for one symbol
kind. During scanning, every line of source is matched against all patterns of
the language. Capture group `:group N` (1-based) is extracted as the symbol
name.

### Comment syntax

The `:line-comment` and `:block-comment` keys tell the scanner what to strip
before pattern matching:

- `:line-comment` — a string like `"//"` or `"#"`
- `:block-comment` — a cons like `("/*" . "*/")` or `("\"\"\"" . "\"\"\"")`

Lines whose first non-whitespace content is a line-comment prefix are skipped.
Block comments are stripped across lines. Languages with no comment syntax can
omit these keys or pass `nil`.

### Inheritance

Languages can inherit patterns from another language, adding or overriding:

```lisp
(deflanguage "typescript"
    (:extensions ("ts") :inherits "javascript")
  (:kind :type :regex "^\\s*interface\\s+([\\w_]+)" :group 1))
```

Resolved pattern order: parent patterns first, own patterns appended.
Circular inheritance is caught at definition time.

### Pattern aliases

Share regex fragments across languages with `defpattern`:

```lisp
(defpattern *id* "[a-zA-Z_][a-zA-Z0-9_]*")
```

Then reference the alias (symbol) in `deflanguage` pattern specs. The alias
expands at compile time during the macro. Built-in aliases:

| Alias      | Regex                                |
|------------|--------------------------------------|
| `*id*`     | `[a-zA-Z_][a-zA-Z0-9_]*`            |
| `*id-js*`  | `[a-zA-Z_$][a-zA-Z0-9_$]*`          |
| `*id-cl*`  | `[a-zA-Z_][a-zA-Z0-9_-]*`           |
| `*id-rb*`  | `[a-zA-Z_][a-zA-Z0-9_?!]*`          |
| `*id-rs*`  | `[a-zA-Z_][a-zA-Z0-9_]*`            |
| `*id-go*`  | `[a-zA-Z_][a-zA-Z0-9_]*`            |
| `*id-java` | `[a-zA-Z_][a-zA-Z0-9_]*`            |

## Symbol kinds

The following kind keywords are recognized across languages:

- `:function` — function/method/subroutine definitions
- `:class` — class/struct/interface/enum definitions
- `:variable` — variable/constant/field declarations
- `:type` — type/typedef/trait definitions
- `:import` — import/include/require/use statements
- `:call` — function/method calls
- `:instance` — instance declarations (Haskell)
- `:macro` — macro definitions (Emacs Lisp)
- `:module` — module declarations (Elixir)

## TUI

The interactive text UI provides a menu-driven interface:

```sh
sbcl --load run.lisp tui
```

Or from the REPL: `(asymfind/tui:interactive)`

Commands available in the TUI:

| Key  | Action                        |
|------|-------------------------------|
| s    | Scan a directory              |
| S    | Search file content by regex  |
| c    | Print ASCII call graph        |
| d    | Print ASCII dependency tree   |
| D    | Export call graph as DOT      |
| w    | Export dependency graph as DOT|
| l    | List symbols                  |
| f    | Find symbol by name           |
| y    | Symbol summary                |
| v    | Save database                 |
| o    | Load database                 |
| q    | Quit                          |

For backward compatibility, the `aceae` symlink also launches the TUI.

## Architecture overview

```
            ┌─────────────────────────────┐
            │        api.lisp             │
            │   CLI main, scan-project,   │
            │   find-symbol*, export-dot   │
            └─────┬───────────────────────┘
                  │
      ┌───────────┼───────────┬──────────────────┐
      ▼           ▼           ▼                  ▼
┌──────────┐ ┌────────┐ ┌───────────┐  ┌──────────────┐
│display   │ │ tui    │ │persistence│  │    cache     │
│.lisp     │ │.lisp   │ │.lisp     │  │   .lisp      │
│ASCII     │ │interact│ │save/load │  │file mod-time │
│graphs    │ │ive menu│ │database  │  │tracking      │
│search    │ │        │ │to file   │  │              │
└──────────┘ └────────┘ └───────────┘  └──────────────┘
                  │                           │
                  ▼                           ▼
┌──────────┐ ┌──────────┐ ┌──────────┐ ┌────────────┐
│graph     │ │dot-export│ │database  │ │regex-parser│
│.lisp     │ │.lisp    │ │.lisp     │ │.lisp       │
│directed  │ │Graphviz  │ │in-memory │ │regex-based │
│graph data│ │DOT export│ │symbol DB │ │parse +     │
│structure │ │         │ │call edges│ │comment strip│
└──────────┘ └──────────┘ └──────────┘ └────────────┘
                                    │
                                    ▼
                            ┌──────────────┐
                            │language-defs │
                            │.lisp         │
                            │deflanguage,  │
                            │defpattern,   │
                            │25 languages  │
                            └──────────────┘
```

All packages are separate under the `asymfind/` namespace:

| Package             | Role                        |
|---------------------|-----------------------------|
| `asymfind/api`       | Top-level API, CLI main     |
| `asymfind/display`   | ASCII graphs, content search|
| `asymfind/tui`       | Interactive text UI         |
| `asymfind/database`  | Symbol database             |
| `asymfind/cache`     | File-modification cache     |
| `asymfind/persistence`| Save/load database         |
| `asymfind/language-defs` | Language registry, DSL  |
| `asymfind/parser-protocol` | Generic parse protocol |
| `asymfind/regex-parser` | Regex implementation    |
| `asymfind/graph`     | Directed graph             |
| `asymfind/dot-export`| Graphviz DOT output        |
| `asymfind/conditions`| Error/condition types      |

## Development

### Run the tests

```sh
cd /home/jorias/asymfind
sbcl --load tests/tests.lisp
```

Or via ASDF:

```lisp
(asdf:test-system :asymfind)
```

All 22 tests pass with zero compile warnings.

### Add a new language

```lisp
(in-package #:asymfind/language-defs)

(deflanguage "my-lang"
    (:extensions ("mlang")
     :line-comment "#"
     :block-comment ("/*" . "*/"))
  (:kind :function :regex "^fn\\s+([\\w_]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))
```

Then `(asdf:load-system :asymfind :force t)` to register it. It will be picked
up automatically by file-extension lookups.

### Recompile

```sh
sbcl --eval '(load "asymfind.asd")' --eval '(asdf:load-system :asymfind :force t)'
```

## License

MIT
