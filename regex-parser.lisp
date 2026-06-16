;;;; src/regex-parser.lisp — regex-based parser backend
;;;;
;;;; REGEX-PARSER implements the PARSE-FILE / PARSE-STRING protocol using
;;;; cl-ppcre.  Scanners are compiled lazily: raw regex strings from
;;;; language definitions are stored in the COMPILED-SCANNER-CACHE hash
;;;; table and compiled only the first time they are needed.  A broken
;;;; regex signals PATTERN-COMPILATION-FAILURE with SKIP and USE-VALUE
;;;; restarts; the rest of the patterns for that language are unaffected.

(in-package #:asymfind/regex-parser)

;;; ── Parser object ────────────────────────────────────────────────────────

(defclass regex-parser ()
  ((scanner-cache :initform (make-hash-table :test #'equal)
                  :reader   compiled-scanner-cache
                  :documentation "Maps regex string -> compiled cl-ppcre scanner."))
  (:documentation
   "Regex-based parser backend.  One instance is usually enough for a whole
run; the scanner cache is shared across all calls on the same instance."))

(defun make-regex-parser ()
  "Construct and return a fresh REGEX-PARSER."
  (make-instance 'regex-parser))

;;; ── Lazy compilation ─────────────────────────────────────────────────────

(defun get-scanner (parser regex-string)
  "Return the compiled scanner for REGEX-STRING, compiling it if necessary.

Signals PATTERN-COMPILATION-FAILURE (with SKIP and USE-VALUE restarts) if
cl-ppcre cannot compile the regex."
  (let ((cache (compiled-scanner-cache parser)))
    (or (gethash regex-string cache)
        (let ((scanner
                (restart-case
                    (handler-case
                        (cl-ppcre:create-scanner regex-string
                                                 :multi-line-mode t
                                                 :case-insensitive-mode nil)
                      (error (e)
                        (error 'pattern-compilation-failure
                               :pattern-string regex-string
                               :pattern-error  e)))
                  (skip ()
                    :report "Skip this pattern."
                    nil)
                  (use-value (v)
                    :report "Supply a pre-compiled scanner."
                    v))))
          (when scanner
            (setf (gethash regex-string cache) scanner))
          scanner))))

;;; ── Core scan logic ──────────────────────────────────────────────────────

(defun scan-lines (parser lines language-name filename)
  "Scan a list of line strings with all patterns for LANGUAGE-NAME.
Returns a list of SOURCE-SYMBOLs.  Duplicate keys (same name+file+line+kind)
are filtered before returning."
  (let* ((clean-lines (strip-comments lines language-name))
         (patterns (asymfind/language-defs:language-patterns language-name))
         (seen     (make-hash-table :test #'equal))
         (results  '()))
    (loop for line-text in clean-lines
          for line-num  from 1
          do (dolist (pat patterns)
               (let ((scanner (get-scanner parser
                                           (asymfind/language-defs:pattern-regex pat))))
                  (when scanner
                    ;; Iterate all matches on the line and grab the right group.
                   (let ((start 0))
                     (loop
                       (multiple-value-bind (ms me rs re)
                           (cl-ppcre:scan scanner line-text :start start)
                         (unless ms (return))
                          (let* ((g    (1- (asymfind/language-defs:pattern-group pat)))
                                 (gs   (when (and (>= g 0) (< g (length rs))) (aref rs g)))
                                 (ge   (when (and (>= g 0) (< g (length re))) (aref re g)))
                                (name (when (and gs ge)
                                        (subseq line-text gs ge))))
                           (when (and name (> (length name) 0))
                             (let* ((sym (make-source-symbol
                                          :name     name
                                          :kind     (asymfind/language-defs:pattern-kind pat)
                                          :file     filename
                                          :line     line-num
                                          :language language-name))
                                    (key (source-symbol-key sym)))
                               (unless (gethash key seen)
                                 (setf (gethash key seen) t)
                                 (push sym results)))))
                         (setf start (max (1+ ms) me)))))))))
    (nreverse results)))

;;; ── Comment stripping ───────────────────────────────────────────────────

(defun %strip-line-comments (lines line-comment-str)
  (if (null line-comment-str)
      lines
      (loop for line in lines
            collect (let ((pos (search line-comment-str line)))
                      (if pos (subseq line 0 pos) line)))))

(defun %strip-block-comments (lines open-str close-str)
  (if (null open-str)
      lines
      (let ((result '())
            (in-block nil))
        (dolist (line lines (nreverse result))
          (if in-block
              (let ((close-pos (search close-str line)))
                (if close-pos
                    (progn
                      (push (subseq line (+ close-pos (length close-str))) result)
                      (setf in-block nil))
                    (push "" result)))
              (let ((open-pos (search open-str line)))
                (if open-pos
                    (let ((after-open (subseq line (+ open-pos (length open-str)))))
                      (let ((close-pos (search close-str after-open)))
                        (if close-pos
                            (push (concatenate 'string
                                    (subseq line 0 open-pos)
                                    (subseq after-open (+ close-pos (length close-str))))
                                  result)
                            (progn
                              (push (subseq line 0 open-pos) result)
                              (setf in-block t)))))
                    (push line result))))))))

(defun strip-comments (lines language-name)
  (multiple-value-bind (line-comment block-comment)
      (asymfind/language-defs:language-comment-syntax language-name)
    (let ((stripped (%strip-line-comments lines line-comment)))
      (if block-comment
          (%strip-block-comments stripped (car block-comment) (cdr block-comment))
          stripped))))

;; ── PARSE-STRING method ──────────────────────────────────────────────────

(defmethod asymfind/parser-protocol:parse-string
    ((parser regex-parser) source-string language-name
     &key (filename "<string>"))
  "Scan SOURCE-STRING for symbols of LANGUAGE-NAME.

If LANGUAGE-NAME is unknown, signals UNKNOWN-LANGUAGE with a SKIP restart
that returns NIL."
  (let ((lang (handler-case (asymfind/language-defs:find-language language-name)
                (asymfind/conditions:unknown-language () nil))))
    (if (null lang)
        nil
        (let ((lines (uiop:split-string source-string :separator '(#\Newline))))
          (scan-lines parser lines language-name filename)))))

;; ── PARSE-FILE method ────────────────────────────────────────────────────

(defmethod asymfind/parser-protocol:parse-file
    ((parser regex-parser) pathname language-name)
  "Read PATHNAME and scan it for symbols.

Signals FILE-SCAN-ERROR with a SKIP restart on any I/O error."
  (restart-case
      (handler-case
          (let* ((namestr (namestring pathname))
                 (source  (uiop:read-file-string pathname))
                 (lines   (uiop:split-string source :separator '(#\Newline))))
            (scan-lines parser lines language-name namestr))
        (error (e)
          (error 'file-scan-error
                 :offending-file pathname
                 :inner-error    e)))
    (skip ()
      :report "Skip this file and continue."
      nil)))
