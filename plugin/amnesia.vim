" amnesia.vim - Write Markdown without remembering Markdown
" コマンド定義のみ。本体は autoload/amnesia.vim（初回実行時にロード）

if exists('g:loaded_amnesia')
    finish
endif
let g:loaded_amnesia = 1

let s:save_cpo = &cpo
set cpo&vim

command! -range -nargs=* -bar -complete=customlist,amnesia#complete_lang MDCode call amnesia#code_block({'line1': <line1>, 'line2': <line2>, 'range': <range>}, <q-args>)
for s:level in range(1, 6)
    execute printf("command! -range -bar MDH%d call amnesia#heading(%d, {'line1': <line1>, 'line2': <line2>, 'range': <range>})", s:level, s:level)
endfor
unlet s:level
command! -range -bar MDBullet call amnesia#bullet({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDNumber call amnesia#numbered({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDCheck call amnesia#checkbox({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDQuote call amnesia#quote({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDBold call amnesia#bold({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDItalic call amnesia#italic({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -nargs=* MDLink call amnesia#link({'line1': <line1>, 'line2': <line2>, 'range': <range>}, <q-args>)
command! -range -nargs=* MDImage call amnesia#image({'line1': <line1>, 'line2': <line2>, 'range': <range>}, <q-args>)
command! -range -bar MDHR call amnesia#hr({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDInlineCode call amnesia#inline_code({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDStrike call amnesia#strike({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDHighlight call amnesia#highlight({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDTable call amnesia#table({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDCheckDone call amnesia#checkbox_done({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -range -bar MDFootnote call amnesia#footnote({'line1': <line1>, 'line2': <line2>, 'range': <range>})
command! -bar MDFiletype setlocal filetype=markdown
command! -range -bar IndentTree call amnesia#indent_tree({'line1': <line1>, 'line2': <line2>, 'range': <range>})

" <Plug>マッピング（デフォルトキーは提供しない・利用者が任意に割当）
" ノーマル/ビジュアル両モードに対応するコマンド群。
" 3要素目が真のコマンドは Ex 範囲指定に対応しており、ノーマルモードの
" カウント（例: 3<Plug>(amnesia-bullet)）をカーソル行からの行数として受け取る。
" それ以外はカウントが範囲として渡るとエラーになるため <C-u> で捨てる
for s:spec in [
    \ ['h1', 'MDH1', 0], ['h2', 'MDH2', 0], ['h3', 'MDH3', 0],
    \ ['h4', 'MDH4', 0], ['h5', 'MDH5', 0], ['h6', 'MDH6', 0],
    \ ['bullet', 'MDBullet', 1], ['number', 'MDNumber', 1],
    \ ['check', 'MDCheck', 1], ['check-done', 'MDCheckDone', 1],
    \ ['quote', 'MDQuote', 1], ['bold', 'MDBold', 0], ['italic', 'MDItalic', 0],
    \ ['inline-code', 'MDInlineCode', 0], ['code', 'MDCode', 1],
    \ ['strike', 'MDStrike', 0], ['highlight', 'MDHighlight', 0],
    \ ['link', 'MDLink', 0], ['image', 'MDImage', 0],
    \ ['table', 'MDTable', 1], ['footnote', 'MDFootnote', 0],
    \ ['indent-tree', 'IndentTree', 1],
    \ ]
    execute printf('nnoremap <silent> <Plug>(amnesia-%s) :%s%s<CR>', s:spec[0], s:spec[2] ? '' : '<C-u>', s:spec[1])
    execute printf('xnoremap <silent> <Plug>(amnesia-%s) <Cmd>call amnesia#visual_dispatch(%s)<CR>', s:spec[0], string(s:spec[1]))
endfor
unlet s:spec

" hr / filetype はビジュアル選択に意味を持たないため、ノーマルモードのみ提供する
nnoremap <silent> <Plug>(amnesia-hr) :<C-u>MDHR<CR>
nnoremap <silent> <Plug>(amnesia-filetype) :<C-u>MDFiletype<CR>

let &cpo = s:save_cpo
unlet s:save_cpo
