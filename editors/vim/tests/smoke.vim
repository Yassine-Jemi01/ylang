set nocompatible
set runtimepath^=editors/vim
filetype plugin indent on
syntax on

let s:probe = tempname() . '.yl'
execute 'edit ' . fnameescape(s:probe)

if &filetype !=# 'ylang'
  echoerr 'YLang Vim smoke test: .yl filetype was not detected'
  cquit 1
endif

if !exists('b:current_syntax') || b:current_syntax !=# 'ylang'
  echoerr 'YLang Vim smoke test: syntax file was not loaded'
  cquit 1
endif

if !hlexists('ylangKeyword')
  echoerr 'YLang Vim smoke test: YLang syntax groups are missing'
  cquit 1
endif

if &l:shiftwidth != 4 || &l:expandtab == 0
  echoerr 'YLang Vim smoke test: indentation defaults were not applied'
  cquit 1
endif

call delete(s:probe)
qa!
