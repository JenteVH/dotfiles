; extends

; Upstream leaves element text as @none. Treat it as a value instead.
(CharData) @string

; Recognize complete scalar values, including surrounding whitespace.
((CharData) @number
  (#match? @number "^[ \t\r\n]*[-+]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][-+]?[0-9]+)?[ \t\r\n]*$")
  (#set! priority 110))

((CharData) @boolean
  (#match? @boolean "^[ \t\r\n]*(true|false)[ \t\r\n]*$")
  (#set! priority 110))
