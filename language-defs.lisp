(in-package #:asymfind/language-defs)

(defstruct (pattern (:constructor make-pattern (kind regex &optional (group 1))))
  (kind  nil :type keyword :read-only t)
  (regex ""  :type string  :read-only t)
  (group 1   :type (integer 0) :read-only t))

(defstruct (language-def (:conc-name language-))
  (name          nil :type (or string symbol))
  (extensions    '() :type list)
  (inherits      nil :type (or null (or string symbol)))
  (own-patterns  '() :type list)
  (line-comment  nil :type (or null string))
  (block-comment nil :type (or null cons)))

;; Pattern aliases (shared regex fragments ala defpattern)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *pattern-aliases* (make-hash-table :test #'equal)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun %resolve-pattern-alias (spec)
    (if (symbolp spec)
        (or (gethash spec *pattern-aliases*)
            (error "Unknown pattern alias: ~S" spec))
        spec)))

(defmacro defpattern (name regex)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setf (gethash ',name *pattern-aliases*) ,regex)
     ',name))

;; Registry

(defvar *language-registry* (make-hash-table :test #'equal))

(defun normalise-name (name)
  (string-downcase (string name)))

(defun register-language (lang-def)
  (setf (gethash (normalise-name (language-name lang-def))
                 *language-registry*)
        lang-def))

(defun find-language (name)
  (or (gethash (normalise-name name) *language-registry*)
      (restart-case
          (error 'unknown-language :language-name name)
        (use-value (v) v)
        (skip () nil))))

(defun list-languages ()
  (loop for k being the hash-keys of *language-registry* collect k))

(defun extension->language (ext)
  (unless (and ext (stringp ext) (plusp (length ext)))
    (return-from extension->language nil))
  (let ((dot-ext (if (char= (char ext 0) #\.)
                     (subseq ext 1)
                     ext)))
    (loop for lang being the hash-values of *language-registry*
          when (member dot-ext (language-extensions lang) :test #'equal)
            return lang)))

;; Cycle detection

(defun check-no-cycle (name &optional (seen '()))
  (let ((key (normalise-name name)))
    (when (member key seen :test #'equal)
      (error 'circular-inheritance
             :cycle-path (append (reverse seen) (list key))))
    (let ((def (gethash key *language-registry*)))
      (when (and def (language-inherits def))
        (check-no-cycle (language-inherits def) (cons key seen))))))

;; Pattern resolution (inheritance)

(defun resolve-patterns (lang-def &optional (visited '()))
  (let ((key (normalise-name (language-name lang-def))))
    (when (member key visited :test #'equal)
      (error 'circular-inheritance
             :cycle-path (reverse (cons key visited))))
    (let ((parent-patterns
            (if (language-inherits lang-def)
                (let ((parent (find-language (language-inherits lang-def))))
                  (if parent
                      (resolve-patterns parent (cons key visited))
                      '()))
                '())))
      (append parent-patterns (language-own-patterns lang-def)))))

(defun language-patterns (name)
  (let ((def (find-language name)))
    (if def (resolve-patterns def) '())))

(defun language-comment-syntax (name)
  (handler-case
      (let ((def (find-language name)))
        (when def
          (values (language-line-comment def)
                  (language-block-comment def))))
    (unknown-language ()
      (values nil nil))))

;; DEFLANGUAGE macro

(defmacro deflanguage (name (&key extensions inherits line-comment block-comment)
                       &body pattern-specs)
  (let ((norm-name (string name)))
    `(progn
       (let ((def (make-language-def
                   :name          ,norm-name
                   :extensions    (list ,@(mapcar #'string extensions))
                   :inherits      ,(when inherits (string inherits))
                   :line-comment  ,line-comment
                   :block-comment ',block-comment
                   :own-patterns
                   (list
                    ,@(mapcar (lambda (spec)
                                (destructuring-bind (&key kind regex (group 1)) spec
                                  `(make-pattern ,kind ,(%resolve-pattern-alias regex) ,group)))
                              pattern-specs)))))
         (register-language def)
         (when (language-inherits def)
           (with-skip-restart
               (format nil "cycle check for language ~A" ,norm-name)
             (check-no-cycle ,norm-name)))
         def))))

;; Pattern aliases (shared regex fragments)

(defpattern *id*     "[a-zA-Z_][a-zA-Z0-9_]*")
(defpattern *id-js*  "[a-zA-Z_$][a-zA-Z0-9_$]*")
(defpattern *id-cl*  "[a-zA-Z_][a-zA-Z0-9_-]*")
(defpattern *id-rb*  "[a-zA-Z_][a-zA-Z0-9_?!]*")
(defpattern *id-rs*  "[a-zA-Z_][a-zA-Z0-9_]*")
(defpattern *id-go*  "[a-zA-Z_][a-zA-Z0-9_]*")
(defpattern *id-java "[a-zA-Z_][a-zA-Z0-9_]*")

;; --- Language definitions ---

(deflanguage "c" (:extensions ("c") :inherits nil
                  :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*(?:[\\w\\*]+\\s+)+([\\w_]+)\\s*\\([^;]*\\)\\s*\\{" :group 1)
  (:kind :variable :regex "^\\s*(?:static\\s+|extern\\s+|const\\s+)*(?:unsigned\\s+|signed\\s+)?(?:int|char|float|double|long|short|void\\s*\\*)\\s+([\\w_]+)\\s*[=;\\[]" :group 1)
  (:kind :type     :regex "^\\s*typedef\\s+(?:struct|union|enum)?\\s*\\{?[^;]*\\}?\\s*([\\w_]+)\\s*;" :group 1)
  (:kind :import   :regex "^#include\\s+[\"<]([^\">\n]+)[\">]" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "c++" (:extensions ("cpp" "cc" "cxx" "c++" "hh" "hpp" "hxx") :inherits "c"
                    :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :class    :regex "^\\s*class\\s+([\\w_]+)" :group 1)
  (:kind :function :regex "^\\s*(?:[\\w_:<>*&]+\\s+)*([\\w_:~]+)\\s*\\([^;]*\\)\\s*(?:const\\s*)?(?:override\\s*)?\\{" :group 1)
  (:kind :type     :regex "^\\s*(?:typedef\\s+)?(?:struct|union|enum(?:\\s+class)?)\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^\\s*(?:static\\s+|extern\\s+|const\\s+|constexpr\\s+|inline\\s+)*(?:[\\w_:<>]+)\\s+([\\w_]+)\\s*[=;{\\[]" :group 1))

(deflanguage "c header" (:extensions ("h") :inherits "c"
                          :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*(?:[\\w\\*]+\\s+)+([\\w_]+)\\s*\\([^;]*\\)\\s*;" :group 1))

(deflanguage "python" (:extensions ("py" "pyw") :inherits nil
                        :line-comment "#" :block-comment ("\"\"\"" . "\"\"\""))
  (:kind :function :regex "^(?:    )*def\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :class    :regex "^class\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^(?:[\\w_]+\\.)*([\\w_]+)\\s*=" :group 1)
  (:kind :import   :regex "^import\\s+([\\w_.]+)" :group 1)
  (:kind :import   :regex "^from\\s+([\\w_.]+)\\s+import" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "java" (:extensions ("java") :inherits nil
                      :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :class    :regex "^\\s*(?:public|private|protected|abstract|final|static)*\\s*(?:class|interface|enum)\\s+([\\w_]+)" :group 1)
  (:kind :function :regex "^\\s*(?:public|private|protected|static|final|abstract|native|synchronized)*\\s*(?:<[^>]*>\\s*)?[\\w_<>\\[\\]]+\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :variable :regex "^\\s*(?:public|private|protected|static|final)*\\s*[\\w_<>\\[\\]]+\\s+([\\w_]+)\\s*[=;]" :group 1)
  (:kind :import   :regex "^import\\s+([\\w_.]+(?:\\.\\*)?)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "javascript" (:extensions ("js" "mjs" "cjs") :inherits nil
                            :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "(?:^|\\s)(?:async\\s+)?function\\s*\\*?\\s+([\\w_$]+)\\s*\\(" :group 1)
  (:kind :function :regex "(?:const|let|var)\\s+([\\w_$]+)\\s*=\\s*(?:async\\s+)?(?:function|\\([^)]*\\)\\s*=>|[\\w_]+\\s*=>)" :group 1)
  (:kind :class    :regex "^\\s*class\\s+([\\w_$]+)" :group 1)
  (:kind :variable :regex "(?:const|let|var)\\s+([\\w_$]+)\\s*=" :group 1)
  (:kind :import   :regex "^import\\s+.*?from\\s+['\"]([^'\"]+)['\"]" :group 1)
  (:kind :import   :regex "require\\(['\"]([^'\"]+)['\"]\\)" :group 1)
  (:kind :call     :regex "([\\w_$]+)\\s*\\(" :group 1))

(deflanguage "typescript" (:extensions ("ts") :inherits "javascript"
                            :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :type     :regex "^\\s*(?:export\\s+)?type\\s+([\\w_]+)\\s*=" :group 1)
  (:kind :type     :regex "^\\s*(?:export\\s+)?interface\\s+([\\w_]+)" :group 1)
  (:kind :type     :regex "^\\s*(?:export\\s+)?enum\\s+([\\w_]+)" :group 1)
  (:kind :function :regex "^\\s*(?:export\\s+)?(?:async\\s+)?function\\s*\\*?\\s+([\\w_$]+)" :group 1))

(deflanguage "jsx" (:extensions ("jsx") :inherits "javascript"
                     :line-comment "//" :block-comment ("/*" . "*/")))

(deflanguage "tsx" (:extensions ("tsx") :inherits "typescript"
                     :line-comment "//" :block-comment ("/*" . "*/")))

(deflanguage "go" (:extensions ("go") :inherits nil
                    :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^func\\s+(?:\\([^)]*\\)\\s+)?([\\w_]+)\\s*\\(" :group 1)
  (:kind :type     :regex "^type\\s+([\\w_]+)\\s+(?:struct|interface)" :group 1)
  (:kind :variable :regex "^var\\s+([\\w_]+)\\s" :group 1)
  (:kind :variable :regex "^\\s*([\\w_]+)\\s*:=" :group 1)
  (:kind :import   :regex "\"([\\w./_-]+)\"" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "rust" (:extensions ("rs") :inherits nil
                      :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*(?:pub(?:\\([^)]*\\))?\\s+)?(?:async\\s+)?fn\\s+([\\w_]+)" :group 1)
  (:kind :type     :regex "^\\s*(?:pub\\s+)?struct\\s+([\\w_]+)" :group 1)
  (:kind :type     :regex "^\\s*(?:pub\\s+)?enum\\s+([\\w_]+)" :group 1)
  (:kind :type     :regex "^\\s*(?:pub\\s+)?trait\\s+([\\w_]+)" :group 1)
  (:kind :type     :regex "^\\s*type\\s+([\\w_]+)\\s*=" :group 1)
  (:kind :variable :regex "^\\s*(?:pub\\s+)?(?:static|const)\\s+([\\w_]+)\\s*:" :group 1)
  (:kind :import   :regex "^\\s*use\\s+([\\w_:]+(?:::\\{[^}]*\\})?)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "ruby" (:extensions ("rb" "rake" "gemspec") :inherits nil
                      :line-comment "#" :block-comment ("=begin" . "=end"))
  (:kind :function :regex "^\\s*def\\s+(?:self\\.)?([\\w_!?]+)" :group 1)
  (:kind :class    :regex "^\\s*class\\s+([\\w_:]+)" :group 1)
  (:kind :class    :regex "^\\s*module\\s+([\\w_:]+)" :group 1)
  (:kind :variable :regex "^\\s*([A-Z][\\w_]*)\\s*=" :group 1)
  (:kind :import   :regex "^\\s*require(?:_relative)?\\s+['\"]([^'\"]+)['\"]" :group 1)
  (:kind :call     :regex "([\\w_!?]+)\\s*(?:\\(|\\s)" :group 1))

(deflanguage "common lisp" (:extensions ("lisp" "lsp" "cl" "asd" "fasl") :inherits nil
                             :line-comment ";" :block-comment ("#|" . "|#"))
  (:kind :function :regex "^\\s*\\(def(?:un|macro|generic|method)\\s+([\\w*+!?<>/-]+)" :group 1)
  (:kind :variable :regex "^\\s*\\(def(?:var|parameter|constant)\\s+([\\w*+!?<>/-]+)" :group 1)
  (:kind :type     :regex "^\\s*\\(def(?:struct|class|type|condition)\\s+([\\w*+!?<>/-]+)" :group 1)
  (:kind :import   :regex "^\\s*\\(?\\:use\\s+#?([\\w*+!?<>/-]+)" :group 1)
  (:kind :call     :regex "\\(([\\w*+!?<>/-]+)\\s" :group 1))

(deflanguage "shell" (:extensions ("sh" "bash" "zsh" "ksh") :inherits nil
                       :line-comment "#")
  (:kind :function :regex "^\\s*(?:function\\s+)?([\\w_-]+)\\s*\\(\\s*\\)" :group 1)
  (:kind :variable :regex "^\\s*([\\w_]+)=" :group 1)
  (:kind :import   :regex "^\\s*(?:\\.|source)\\s+([\\S]+)" :group 1)
  (:kind :call     :regex "^\\s*([\\w_-]+)\\s" :group 1))

;; --- New languages from CEAE ---

(deflanguage "perl" (:extensions ("pl" "pm") :inherits nil
                      :line-comment "#" :block-comment ("=pod" . "=cut"))
  (:kind :function :regex "^\\s*sub\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^\\s*(?:my|our|local)\\s+\\$([\\w_]+)" :group 1)
  (:kind :import   :regex "^\\s*use\\s+([\\w_:]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*(?:\\(|\\s)" :group 1))

(deflanguage "ocaml" (:extensions ("ml" "mli") :inherits nil
                       :line-comment "" :block-comment ("(*" . "*)"))
  (:kind :function :regex "^\\s*let\\s+(?:rec\\s+)?([\\w_']+)\\s" :group 1)
  (:kind :type     :regex "^\\s*type\\s+([\\w_']+)" :group 1)
  (:kind :variable :regex "^\\s*let\\s+([\\w_']+)\\s*=" :group 1)
  (:kind :import   :regex "^\\s*open\\s+([\\w_.]+)" :group 1)
  (:kind :call     :regex "([\\w_']+)\\s" :group 1))

(deflanguage "scheme" (:extensions ("scm" "ss") :inherits nil
                        :line-comment ";" :block-comment ("#|" . "|#"))
  (:kind :function :regex "^\\s*\\(\\s*define\\s+\\(([\\w_-]+)" :group 1)
  (:kind :variable :regex "^\\s*\\(\\s*define\\s+([\\w_-]+)" :group 1)
  (:kind :call     :regex "\\(([\\w_-]+)\\s" :group 1))

(deflanguage "emacs lisp" (:extensions ("el") :inherits nil
                            :line-comment ";" :block-comment ("#|" . "|#"))
  (:kind :function :regex "^\\s*\\(\\s*defun\\s+([\\w_-]+)" :group 1)
  (:kind :function :regex "^\\s*\\(\\s*defmacro\\s+([\\w_-]+)" :group 1)
  (:kind :variable :regex "^\\s*\\(\\s*defvar\\s+([\\w_-]+)" :group 1)
  (:kind :variable :regex "^\\s*\\(\\s*defcustom\\s+([\\w_-]+)" :group 1)
  (:kind :call     :regex "\\(([\\w_-]+)\\s" :group 1))

(deflanguage "scala" (:extensions ("scala") :inherits nil
                       :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*def\\s+([\\w_]+)\\s*" :group 1)
  (:kind :class    :regex "^\\s*(?:case\\s+)?(?:class|object|trait)\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^\\s*val\\s+([\\w_]+)\\s*=" :group 1)
  (:kind :variable :regex "^\\s*var\\s+([\\w_]+)\\s*=" :group 1)
  (:kind :import   :regex "^\\s*import\\s+([\\w_.]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*" :group 1))

(deflanguage "kotlin" (:extensions ("kt" "kts") :inherits nil
                        :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*fun\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :class    :regex "^\\s*(?:data\\s+)?(?:class|object|enum\\s+class)\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^\\s*(?:val|var)\\s+([\\w_]+)\\s*" :group 1)
  (:kind :import   :regex "^\\s*import\\s+([\\w_.*]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "swift" (:extensions ("swift") :inherits nil
                       :line-comment "//" :block-comment ("/*" . "*/"))
  (:kind :function :regex "^\\s*(?:public|private|internal|fileprivate|open|static|class)\\s+func\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :class    :regex "^\\s*(?:public|private|internal|fileprivate|open|final)\\s*(?:class|struct|enum|protocol|extension)\\s+([\\w_]+)" :group 1)
  (:kind :variable :regex "^\\s*(?:var|let)\\s+([\\w_]+)\\s*" :group 1)
  (:kind :import   :regex "^\\s*import\\s+(?:\\w+\\.)*([\\w_]+)" :group 1)
  (:kind :call     :regex "([\\w_]+)\\s*\\(" :group 1))

(deflanguage "lua" (:extensions ("lua") :inherits nil
                     :line-comment "--" :block-comment ("--[[" . "]]"))
  (:kind :function :regex "^\\s*(?:local\\s+)?function\\s+([\\w_]+)\\s*\\(" :group 1)
  (:kind :variable :regex "^\\s*(?:local\\s+)?([\\w_]+)\\s*=" :group 1)
  (:kind :import   :regex "^\\s*require\\s+[\"']([^\"']+)[\"']" :group 1)
  (:kind :call     :regex "([\\w_.]+)\\s*\\(" :group 1))

(deflanguage "elixir" (:extensions ("ex" "exs") :inherits nil
                        :line-comment "#")
  (:kind :function :regex "^\\s*def(?:p|macro)?\\s+([\\w_!?]+)" :group 1)
  (:kind :class    :regex "^\\s*def(?:module|struct|protocol|impl)\\s+([\\w_.]+)" :group 1)
  (:kind :variable :regex "^\\s*([\\w_]+)\\s*=" :group 1)
  (:kind :import   :regex "^\\s*(?:import|alias|use|require)\\s+([\\w_.]+)" :group 1)
  (:kind :call     :regex "([\\w_!?]+)\\s*(?:\\(|\\s)" :group 1))

(deflanguage "haskell" (:extensions ("hs" "lhs") :inherits nil
                         :line-comment "--" :block-comment ("{-" . "-}"))
  (:kind :function :regex "^\\s*([\\w_']+)\\s*(?::[:\\s]|\\s*=\\s)"
   :group 1)
  (:kind :type     :regex "^\\s*data\\s+(?:=>\\s+)?([\\w_']+)" :group 1)
  (:kind :type     :regex "^\\s*type\\s+(?:=>\\s+)?([\\w_']+)" :group 1)
  (:kind :type     :regex "^\\s*newtype\\s+(?:=>\\s+)?([\\w_']+)" :group 1)
  (:kind :class    :regex "^\\s*class\\s+(?:=>\\s+)?([\\w_']+)" :group 1)
  (:kind :instance :regex "^\\s*instance\\s+([\\w_']+)" :group 1)
  (:kind :import   :regex "^\\s*import\\s+(?:qualified\\s+)?([\\w_.]+)" :group 1)
  (:kind :call     :regex "([\\w_']+)\\s" :group 1))
