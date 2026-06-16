;;;; src/packages.lisp — package declarations for asymfind
;;;;
;;;; All packages are defined here in one place so load-order issues
;;;; cannot arise and the dependency graph is easy to audit.

(defpackage #:asymfind/conditions
  (:use #:cl)
  (:export
   ;; Condition types
   #:asymfind-error
   #:unknown-language
   #:circular-inheritance
   #:pattern-compilation-failure
   #:file-scan-error
   #:database-persistence-error
   ;; Accessors
   #:unknown-language-name
   #:cycle-path
   #:pattern-string
   #:pattern-error
   #:offending-file
   #:inner-error
   ;; Utility macros
   #:with-skip-restart
   #:with-use-value-restart))

(defpackage #:asymfind/language-defs
  (:use #:cl #:asymfind/conditions)
  (:export
   ;; Language registry
   #:define-language
   #:find-language
   #:list-languages
   #:language-patterns
   #:language-extensions
   #:language-name
   #:language-inherits
   #:language-line-comment
   #:language-block-comment
   #:language-comment-syntax
   ;; Pattern record
   #:pattern
   #:pattern-kind
   #:pattern-regex
   #:pattern-group
   ;; Pattern aliases
   #:defpattern
   #:*pattern-aliases*
   ;; Macro DSL
   #:deflanguage
   ;; Helpers
   #:resolve-patterns
   #:extension->language))

(defpackage #:asymfind/parser-protocol
  (:use #:cl #:asymfind/conditions #:asymfind/language-defs)
  (:export
   ;; Generic function protocol
   #:defparser
   #:parse-file
   #:parse-string
   ;; Symbol record
   #:source-symbol
   #:source-symbol-name
   #:source-symbol-kind
   #:source-symbol-file
   #:source-symbol-line
   #:source-symbol-language
   #:make-source-symbol
   #:source-symbol-key))

(defpackage #:asymfind/regex-parser
  (:use #:cl #:cl-ppcre #:asymfind/conditions #:asymfind/language-defs
        #:asymfind/parser-protocol)
  (:shadow #:parse-string)
  (:export
   #:regex-parser
   #:make-regex-parser
   #:compiled-scanner-cache))

(defpackage #:asymfind/database
  (:use #:cl #:asymfind/conditions #:asymfind/parser-protocol)
  (:export
   #:database
   #:make-database
   #:db-add-symbol
   #:db-add-symbols
   #:db-lookup
   #:db-symbols
   #:db-symbols-by-kind
   #:db-symbols-by-file
   #:db-clear
   #:db-size
   #:db-add-call
   #:db-calls
   #:db-callers
   #:db-add-dependency
   #:db-dependencies
   #:db-dependents
   ;; Struct accessors (used by other modules)
   #:database-symbols
   #:database-calls
   #:database-callers
   #:database-dependencies
   #:database-dependents))

(defpackage #:asymfind/cache
  (:use #:cl #:asymfind/database)
  (:export
   #:file-cache
   #:make-file-cache
   #:cache-needs-rescan-p
   #:cache-record-scan
   #:cache-invalidate
   #:cache-save
   #:cache-load))

(defpackage #:asymfind/graph
  (:use #:cl #:asymfind/database)
  (:export
   #:build-call-graph
   #:build-dependency-graph
   #:graph-nodes
   #:graph-edges
   #:graph-node-label
   #:make-graph))

(defpackage #:asymfind/dot-export
  (:use #:cl #:asymfind/graph #:asymfind/database)
  (:export
   #:graph->dot
   #:database->call-dot
   #:database->dependency-dot
   #:write-dot-file))

(defpackage #:asymfind/persistence
  (:use #:cl #:asymfind/conditions #:asymfind/database)
  (:export
   #:save-database
   #:load-database))

(defpackage #:asymfind/display
  (:use #:cl #:asymfind/database #:asymfind/graph)
  (:export
   #:*skip-dirs*
   #:show-call-graph
   #:show-dependencies
   #:search-regex
   #:symbol-summary))

(defpackage #:asymfind/api
  (:use #:cl
        #:asymfind/conditions
        #:asymfind/language-defs
        #:asymfind/parser-protocol
        #:asymfind/regex-parser
        #:asymfind/database
        #:asymfind/cache
        #:asymfind/graph
        #:asymfind/dot-export
        #:asymfind/persistence
        #:asymfind/display)
  (:shadow #:save-database #:load-database)
  (:export
   ;; High-level scanning
   #:scan-project
   #:scan-file
   ;; Database management
   #:make-fresh-database
   #:current-database
   #:*current-database*
   ;; Queries
   #:lookup-symbol
   #:find-callers
   #:find-dependencies
   #:search-regex
   ;; Export
   #:export-dot
   ;; Display
   #:print-symbols
   #:show-call-graph
   #:show-dependencies
   #:symbol-summary
   ;; Persistence
   #:save-database
   #:load-database
   #:reset-database
   ;; CLI entry point
   #:main
   #:tui))

(defpackage #:asymfind/tui
  (:use #:cl #:asymfind/api #:asymfind/display
        #:asymfind/language-defs #:asymfind/parser-protocol)
  (:export
   #:ceae
   #:interactive))
