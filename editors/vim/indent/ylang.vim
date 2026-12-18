if exists("b:did_indent")
  finish
endif
let b:did_indent = 1

setlocal autoindent
setlocal smartindent
setlocal shiftwidth=4
setlocal softtabstop=4
setlocal expandtab
