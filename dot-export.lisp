(in-package #:asymfind/dot-export)

(defun sanitise-id (str)
  (with-output-to-string (s)
    (loop for ch across str
          do (if (or (alphanumericp ch) (char= ch #\_))
                 (write-char ch s)
                 (write-char #\_ s)))))

(defun graph->dot (graph &key (graph-name "g") (rankdir "LR"))
  (with-output-to-string (s)
    (format s "digraph ~A {~%" (sanitise-id graph-name))
    (format s "  rankdir=~A;~%" rankdir)
    (format s "  node [shape=box, style=rounded];~%")
    (format s "  edge [color=gray];~%")
    (dolist (node (asymfind/graph:graph-nodes graph))
      (let* ((label (or (asymfind/graph:graph-node-label graph node)
                        (file-namestring (princ-to-string node))))
             (safe  (sanitise-id (princ-to-string node))))
        (format s "  ~A [label=~S];~%" safe label)))
    (dolist (edge (asymfind/graph:graph-edges graph))
      (let ((from (sanitise-id (princ-to-string (getf edge :from))))
            (to   (sanitise-id (princ-to-string (getf edge :to)))))
        (format s "  ~A -> ~A;~%" from to)))
    (format s "}~%")))

(defun database->call-dot (db &key (graph-name "call_graph"))
  (graph->dot (asymfind/graph:build-call-graph db)
              :graph-name graph-name))

(defun database->dependency-dot (db &key (graph-name "dependency_graph"))
  (graph->dot (asymfind/graph:build-dependency-graph db)
              :graph-name graph-name :rankdir "LR"))

(defun write-dot-file (dot-string pathname)
  (restart-case
      (handler-case
          (with-open-file (f pathname :direction :output
                               :if-exists :supersede)
            (write-string dot-string f)
            (format t "~&DOT written to ~A~%" (namestring pathname))
            (values t))
        (error (e)
          (error 'asymfind/conditions:database-persistence-error
                 :offending-file pathname
                 :inner-error    e)))
    (skip ()
      :report "Skip writing the DOT file."
      nil)))
