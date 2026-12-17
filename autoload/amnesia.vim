" amnesia.vim - Write Markdown without remembering Markdown
" NotionLike Markdownコマンド本体（autoload・初回コマンド実行時にロード）

let s:save_cpo = &cpo
set cpo&vim

" echoerr は例外を投げてスクリプトの実行を中断してしまい、また表示も
" スタックトレース付きの2行になる。想定内のユーザー向けエラーは
" echohl + echomsg で中断せずに表示する（呼び出し元は必ず return する）
function! s:error(msg) abort
    echohl ErrorMsg
    echomsg a:msg
    echohl None
endfunction

function! s:is_url(text) abort
    let l:trimmed = trim(a:text)
    if empty(l:trimmed)
        return 0
    endif
    return l:trimmed =~# '^\a[A-Za-z0-9+.-]*://\S\+$'
        \ || l:trimmed =~# '^www\.\S\+$'
        \ || l:trimmed =~# '^mailto:\S\+$'
endfunction

" MDImage 用：URL に加えて、相対パス（"/" を含む）や画像ファイル名も
" リンク先として扱う。空白を含むものは alt テキストとみなす
function! s:is_image_target(text) abort
    let l:trimmed = trim(a:text)
    if empty(l:trimmed) || l:trimmed =~# '\s'
        return 0
    endif
    return s:is_url(l:trimmed)
        \ || stridx(l:trimmed, '/') >= 0
        \ || l:trimmed =~? '\.\%(png\|jpe\=g\|gif\|svg\|webp\|avif\|bmp\|ico\)$'
endfunction

function! s:is_blank(line) abort
    return a:line =~# '^\s*$'
endfunction

function! s:has_visual_selection(opts) abort
    if get(a:opts, 'range', 0) == 0
        return 0
    endif

    let line_start = getpos("'<")[1]
    let line_end = getpos("'>")[1]
    if line_start == 0 || line_end == 0
        return 0
    endif

    " 1文字だけの選択（start==end）も正当なビジュアル選択として扱う。
    " <Plug>マッピング経由（amnesia#visual_dispatch）は毎回マークを
    " 選択直後に設定し直すため常に安全。直接 :5,5Command のように明示的
    " Ex 範囲を打った場合、過去の名残りマークがたまたま同じ行に一致すると
    " 誤って選択扱いされ得るが、既知の制限としてdocに明記する。
    return get(a:opts, 'line1', 0) == line_start && get(a:opts, 'line2', 0) == line_end
endfunction

function! s:has_explicit_line_range(opts) abort
    return get(a:opts, 'range', 0) > 0 && !s:has_visual_selection(a:opts)
endfunction

function! s:reject_explicit_line_range(opts, command_name) abort
    if s:has_explicit_line_range(a:opts)
        call s:error(a:command_name . ' does not support Ex line ranges')
        return 1
    endif
    return 0
endfunction

function! s:reject_blockwise_visual(opts, command_name) abort
    if s:is_blockwise_visual(a:opts)
        call s:error(a:command_name . ' does not support blockwise (Ctrl-V) selection')
        return 1
    endif
    return 0
endfunction

" <Plug>マッピング（ビジュアルモード）からの呼び出し専用のディスパッチャ。
" mode()/getpos('v')/getpos('.') で選択範囲を確定させてから明示的に
" '</'>マークをその場で設定するため、過去の名残りマーク（stale marks）に
" 依存する曖昧さが生じない。
function! amnesia#visual_dispatch(cmdname) abort
    let l:start = getpos('v')
    let l:end = getpos('.')
    if l:start[1] > l:end[1] || (l:start[1] == l:end[1] && l:start[2] > l:end[2])
        let [l:start, l:end] = [l:end, l:start]
    endif
    execute "normal! \<Esc>"
    call setpos("'<", l:start)
    call setpos("'>", l:end)
    execute "'<,'>" . a:cmdname
endfunction

function! s:move_cursor_and_startinsert(line_num, col) abort
    call cursor(a:line_num, a:col + 1)
    startinsert
endfunction

" "[primary](url)" のうち空欄側（which: 'primary' / 'url'）へカーソルを移して
" 挿入モードに入る。区切り文字を検索するとテキスト中の "(" 等に誤って
" 止まるため、挿入した文字列の長さから位置を直接計算する
function! s:focus_bracket(line_num, start_col, kind, primary, which) abort
    let l:offset = strlen(a:kind.prefix) + 1
    if a:which ==# 'url'
        let l:offset += strlen(a:primary) + 2
    endif
    call s:move_cursor_and_startinsert(a:line_num, a:start_col + l:offset)
endfunction

" link/image共通：[primary](url) 形式の引数から挿入内容を組み立てる
function! s:build_bracket_insert_spec(kind, args) abort
    if len(a:args) > 2
        return {'error': a:kind.cmd . ' accepts at most 2 arguments: [' . a:kind.primary_key . '] [url]'}
    endif

    if len(a:args) == 2
        return {'primary': a:args[0], 'url': a:args[1], 'focus': ''}
    endif

    if len(a:args) == 1
        if a:kind.is_target(a:args[0])
            return {'primary': '', 'url': a:args[0], 'focus': 'primary'}
        endif
        return {'primary': a:args[0], 'url': '', 'focus': 'url'}
    endif

    return {}
endfunction

function! s:build_code_block_spec(args) abort
    if len(a:args) > 1
        return {'error': 'MDCode accepts at most 1 argument: [language]'}
    endif

    return {'lang': get(a:args, 0, '')}
endfunction

" コマンド引数を空白区切りで分割する。
" - 引用符（" / '）はトークンの先頭にあるときだけ引用符として働く
"   （"Bob's" のような語中のアポストロフィはそのまま文字として扱う）
" - "\" は引用符・空白・"\" の直前でのみエスケープとして働く
"   （"C:\img\a.png" のようなパスのバックスラッシュは保持する）
function! s:parse_command_args(raw_args, cmd_name) abort
    let l:args = []
    let l:current = ''
    let l:quote = ''
    let l:in_token = 0
    let l:chars = split(a:raw_args, '\zs')
    let l:i = 0

    while l:i < len(l:chars)
        let l:ch = l:chars[l:i]
        let l:next = get(l:chars, l:i + 1, '')
        if l:ch ==# '\' && (l:next ==# '\' || l:next ==# '"' || l:next ==# "'" || l:next =~# '^\s$')
            let l:current .= l:next
            let l:in_token = 1
            let l:i += 1
        elseif !empty(l:quote)
            if l:ch ==# l:quote
                let l:quote = ''
            else
                let l:current .= l:ch
            endif
        elseif !l:in_token && (l:ch ==# '"' || l:ch ==# "'")
            let l:quote = l:ch
            let l:in_token = 1
        elseif l:ch =~# '\s'
            if !empty(l:current)
                call add(l:args, l:current)
            endif
            let l:current = ''
            let l:in_token = 0
        else
            let l:current .= l:ch
            let l:in_token = 1
        endif
        let l:i += 1
    endwhile

    if !empty(l:quote)
        return {'error': a:cmd_name . ' has an unmatched quote in its arguments'}
    endif

    if !empty(l:current)
        call add(l:args, l:current)
    endif

    return {'args': l:args}
endfunction

" バイト位置（0始まり）を文字位置へ変換する。行末以降は行の文字数を返す
" （charidx() は範囲外で -1 を返し、その扱いが Vim のバージョンで異なるため）
function! s:byte_to_char_index(line, byte_idx) abort
    if a:byte_idx >= strlen(a:line)
        return strchars(a:line)
    endif
    return charidx(a:line, max([a:byte_idx, 0]))
endfunction

" from_col / to_col は 1 始まりのバイト桁。end_inclusive が偽の場合、
" to_col の文字は選択に含めない（'selection' が exclusive のとき）
function! s:split_by_visual_cols(line, from_col, to_col, end_inclusive) abort
    let l:start_char = s:byte_to_char_index(a:line, a:from_col - 1)
    let l:end_char = s:byte_to_char_index(a:line, a:to_col - 1)
    if a:end_inclusive
        let l:end_char = min([l:end_char + 1, strchars(a:line)])
    endif
    let l:selected_len = max([l:end_char - l:start_char, 0])
    return [
        \ strcharpart(a:line, 0, l:start_char),
        \ strcharpart(a:line, l:start_char, l:selected_len),
        \ strcharpart(a:line, l:end_char),
        \ ]
endfunction
" 選択範囲のテキストを取得するヘルパー関数
function! s:get_visual_selection() abort
    let [line_start, column_start] = getpos("'<")[1:2]
    let [line_end, column_end] = getpos("'>")[1:2]
    let lines = getline(line_start, line_end)
    if len(lines) == 0
        return [line_start, line_end, [], '', '']
    endif

    let prefix = ''
    let suffix = ''
    let visual_type = visualmode()

    if visual_type ==# 'V' || column_start == 0 || column_end == 0
        return [line_start, line_end, lines, prefix, suffix]
    endif

    " 'selection' が exclusive の場合、'> は選択終端の1文字先を指す。
    " ただし開始と終了が同じ位置のときは、Vim 本体と同様にその1文字を選択とみなす
    let l:end_inclusive = &selection !=# 'exclusive'
        \ || (line_start == line_end && column_start == column_end)

    if line_start == line_end
        let [prefix, lines[0], suffix] = s:split_by_visual_cols(lines[0], column_start, column_end, l:end_inclusive)
    else
        let [prefix, lines[0], _] = s:split_by_visual_cols(lines[0], column_start, strlen(lines[0]), 1)
        let [_, lines[-1], suffix] = s:split_by_visual_cols(lines[-1], 1, column_end, l:end_inclusive)
    endif

    return [line_start, line_end, lines, prefix, suffix]
endfunction

" 行単位で意味を持つコマンド用：選択の種別（charwise/linewise/blockwise）に
" 関わらず、選択範囲の行全体をそのまま返す（列方向の分割は一切行わない）
function! s:get_visual_selection_lines() abort
    let line_start = getpos("'<")[1]
    let line_end = getpos("'>")[1]
    return [line_start, line_end, getline(line_start, line_end)]
endfunction

function! s:is_blockwise_visual(opts) abort
    return s:has_visual_selection(a:opts) && visualmode() ==# "\<C-v>"
endfunction

" カーソル位置にテキストを挿入するヘルパー関数
function! s:insert_at_cursor(text) abort
    let pos = getpos('.')
    let col = pos[2] - 1

    let current_line = getline('.')
    let new_line = strpart(current_line, 0, col) . a:text . strpart(current_line, col)
    call setline('.', new_line)

    " カーソル位置を挿入したテキストの後ろに移動
    call cursor(pos[1], pos[2] + len(a:text))
endfunction

function! s:replace_lines(start_line, end_line, new_lines) abort
    if empty(a:new_lines)
        execute a:start_line . ',' . a:end_line . 'delete _'
        return
    endif

    " setline()にリストを渡すと start_line 以降を new_lines の行数分
    " 上書きしてしまうため、元範囲と重なる分だけ setline() し、
    " 超過分は append()、不足分は delete で調整する（範囲外の行を破壊しない）
    let l:overlap = a:end_line - a:start_line + 1
    call setline(a:start_line, a:new_lines[: l:overlap - 1])

    if len(a:new_lines) > l:overlap
        call append(a:end_line, a:new_lines[l:overlap :])
    elseif len(a:new_lines) < l:overlap
        execute (a:start_line + len(a:new_lines)) . ',' . a:end_line . 'delete _'
    endif
endfunction

" 共通の選択範囲処理関数
function! s:process_visual_selection(process_fn, opts) abort
    if s:has_visual_selection(a:opts)
        let [start_line, end_line, lines, prefix, suffix] = s:get_visual_selection()
        if len(lines) > 0
            " 各行に処理を適用
            let new_lines = a:process_fn(lines)
            if len(new_lines) > 0
                let new_lines[0] = prefix . new_lines[0]
                let new_lines[-1] = new_lines[-1] . suffix
            endif
            call s:replace_lines(start_line, end_line, new_lines)
            return 1
        endif
    endif
    return 0
endfunction

" 行単位コマンド用：選択種別に関わらず行全体へ process_fn を適用する
function! s:process_visual_selection_lines(process_fn, opts, ...) abort
    let l:PostProcess = a:0 > 0 ? a:1 : v:null
    if s:has_visual_selection(a:opts)
        let [start_line, end_line, lines] = s:get_visual_selection_lines()
        if len(lines) > 0
            let new_lines = a:process_fn(lines)
            call s:replace_lines(start_line, end_line, new_lines)
            if type(l:PostProcess) == type(function('tr'))
                call l:PostProcess(start_line)
            endif
            return 1
        endif
    endif
    return 0
endfunction

function! s:process_line_range(process_fn, opts, ...) abort
    let l:PostProcess = a:0 > 0 ? a:1 : v:null
    if s:process_visual_selection_lines(a:process_fn, a:opts, l:PostProcess)
        return 1
    endif

    if get(a:opts, 'range', 0) > 0
        let l:start_line = a:opts.line1
        let l:end_line = a:opts.line2
        let l:new_lines = a:process_fn(getline(l:start_line, l:end_line))
        call s:replace_lines(l:start_line, l:end_line, l:new_lines)
        if type(l:PostProcess) == type(function('tr'))
            call l:PostProcess(l:start_line)
        else
            call cursor(l:start_line, 1)
        endif
        return 1
    endif

    return 0
endfunction

" 空行でない行にのみ処理を適用するラッパー関数
function! s:process_non_empty_lines(lines, prefix, ...) abort
    let suffix = a:0 > 0 ? a:1 : ''
    let new_lines = []
    for line in a:lines
        if line !~ '^\s*$'  " 完全な空行でない場合のみ処理
            call add(new_lines, a:prefix . line . suffix)
        else
            call add(new_lines, line)
        endif
    endfor
    return new_lines
endfunction

function! s:insert_template_and_focus(text, cursor_offset) abort
    call s:insert_at_cursor(a:text)
    let l:pos = getpos('.')
    call s:move_cursor_and_startinsert(l:pos[1], l:pos[2] - 1 + a:cursor_offset)
endfunction

function! s:transform_current_line(Fn) abort
    let l:line_num = line('.')
    call setline(l:line_num, a:Fn(getline(l:line_num)))
    call cursor(l:line_num, 1)
endfunction

function! s:get_selection_text(lines) abort
    let l:selection = []
    for l:line in a:lines
        if l:line !~ '^\s*$'
            call add(l:selection, trim(l:line))
        endif
    endfor
    return join(l:selection, ' ')
endfunction

function! s:parse_basic_link(text) abort
    return matchlist(a:text, '^\[\(.*\)\](\([^)]\+\))$')
endfunction

function! s:parse_basic_image(text) abort
    return matchlist(a:text, '^!\[\(.*\)\](\([^)]\+\))$')
endfunction

function! s:toggle_wrapped_text(text, prefix, suffix) abort
    " `**bold**` は斜体ではない。先頭・末尾の "*" が奇数個のときだけ斜体として
    " 扱い、偶数個なら未ラップとみなして `***bold***` にする
    if a:prefix ==# '*' && a:suffix ==# '*'
        let l:lead = strlen(matchstr(a:text, '^\*\+'))
        let l:trail = strlen(matchstr(a:text, '\*\+$'))
        if min([l:lead, l:trail]) % 2 == 0
            return ''
        endif
    endif

    " \V（very nomagic）では "\" 以外がすべてリテラルになるため、"~"
    " （直前の :s 置換文字列）や "*" "[" を個別にエスケープする必要がない
    let l:pattern = '\V\^' . escape(a:prefix, '\') . '\(\.\*\)' . escape(a:suffix, '\') . '\$'
    let l:match = matchlist(a:text, l:pattern)
    return len(l:match) > 0 ? l:match[1] : ''
endfunction

function! s:process_wrapping(lines, prefix, suffix) abort
    if len(a:lines) == 1
        let l:inner = s:toggle_wrapped_text(a:lines[0], a:prefix, a:suffix)
        if l:inner !=# ''
            return [l:inner]
        endif
    endif
    return s:process_non_empty_lines(a:lines, a:prefix, a:suffix)
endfunction

function! s:normalize_heading_line(line, level) abort
    if a:line =~ '^\s*$'
        return a:line
    endif
    let l:match = matchlist(a:line, '^\(\s*\)\(#\+\)\s*\(.*\)$')
    if len(l:match) > 0
        if len(l:match[2]) == a:level
            return l:match[1] . l:match[3]
        endif
        return l:match[1] . repeat('#', a:level) . ' ' . l:match[3]
    endif
    let l:parts = matchlist(a:line, '^\(\s*\)\(.*\)$')
    return l:parts[1] . repeat('#', a:level) . ' ' . l:parts[2]
endfunction

" 番号付きリストのマーカーとして認識するパターン。既定（numeric）は数字のみ。
" 英単語で始まる文（"Yes. I agree." 等）を番号付き行と誤認して本文を
" 消さないよう、英字マーカーは fancy 指定時に限り、かつ短いものだけ認める
function! s:number_marker_pattern() abort
    if get(g:, 'amnesia_number_style', 'numeric') ==# 'fancy'
        return '\%(\d\+\|\l\{1,2}\|[ivxlcdm]\+\)'
    endif
    return '\d\+'
endfunction

" 行をリスト要素として分解する。
" kind は 'check' / 'bullet' / 'number' / 'none' のいずれか
function! s:parse_list_line(line) abort
    " "]" の直後は空白か行末に限る（"[x](url)" のようなリンクを誤認しない）
    let l:m = matchlist(a:line, '^\(\s*\)\%([-*+]\s\+\)\=\[\([ xX]\)\]\%(\s\+\(.*\)\)\=$')
    if !empty(l:m)
        return {'indent': l:m[1], 'kind': 'check', 'checked': l:m[2] !=# ' ', 'body': l:m[3]}
    endif

    let l:m = matchlist(a:line, '^\(\s*\)[-*+]\%(\s\+\(.*\)\)\=$')
    if !empty(l:m)
        return {'indent': l:m[1], 'kind': 'bullet', 'checked': 0, 'body': l:m[2]}
    endif

    let l:m = matchlist(a:line, '^\(\s*\)' . s:number_marker_pattern() . '\.\s\+\(.*\)$')
    if !empty(l:m)
        return {'indent': l:m[1], 'kind': 'number', 'checked': 0, 'body': l:m[2]}
    endif

    let l:m = matchlist(a:line, '^\(\s*\)\(.*\)$')
    return {'indent': l:m[1], 'kind': 'none', 'checked': 0, 'body': l:m[2]}
endfunction

" 箇条書き / チェックボックスのトグル。非空行がすべて対象の状態なら
" マーカーを外し、そうでなければ全行を対象の状態へ揃える。
" 他種のリストマーカー（"*" "1." 等）は二重にせず付け替える
function! s:toggle_list_lines(lines, kind, checked) abort
    let l:items = map(copy(a:lines), {_, line -> s:is_blank(line) ? {} : s:parse_list_line(line)})

    let l:all_set = 0
    for l:item in l:items
        if empty(l:item)
            continue
        endif
        let l:all_set = l:item.kind ==# a:kind && (a:kind !=# 'check' || l:item.checked == a:checked)
        if !l:all_set
            break
        endif
    endfor

    let l:marker = a:kind ==# 'check' ? '- [' . (a:checked ? 'x' : ' ') . '] ' : '- '
    let l:result = []
    for l:i in range(len(a:lines))
        let l:item = l:items[l:i]
        if empty(l:item)
            call add(l:result, a:lines[l:i])
        elseif l:all_set
            call add(l:result, l:item.indent . l:item.body)
        else
            call add(l:result, l:item.indent . l:marker . l:item.body)
        endif
    endfor
    return l:result
endfunction

" 引用のトグル。非空行がすべて引用済みなら解除し、そうでなければ未引用の
" 行に付与する。非空行に挟まれた空行にも ">" を付けて、段落をまたいでも
" 1つの引用ブロックになるようにする
function! s:toggle_quote_lines(lines) abort
    let l:first = -1
    let l:last = -1
    let l:all_quoted = 1
    for l:i in range(len(a:lines))
        if s:is_blank(a:lines[l:i])
            continue
        endif
        let l:first = l:first == -1 ? l:i : l:first
        let l:last = l:i
        if a:lines[l:i] !~# '^\s*>'
            let l:all_quoted = 0
        endif
    endfor

    if l:first == -1
        return copy(a:lines)
    endif

    if l:all_quoted
        return map(copy(a:lines), {_, line -> substitute(line, '^\(\s*\)>\s*', '\1', '')})
    endif

    let l:result = []
    for l:i in range(len(a:lines))
        let l:line = a:lines[l:i]
        if s:is_blank(l:line)
            call add(l:result, l:i > l:first && l:i < l:last ? '>' : l:line)
        elseif l:line =~# '^\s*>'
            call add(l:result, l:line)
        else
            let l:parts = matchlist(l:line, '^\(\s*\)\(.*\)$')
            call add(l:result, l:parts[1] . '> ' . l:parts[2])
        endif
    endfor
    return l:result
endfunction

function! s:to_alpha(index) abort
    let l:index = a:index
    let l:chars = []
    while l:index > 0
        let l:rem = (l:index - 1) % 26
        call insert(l:chars, nr2char(char2nr('a') + l:rem), 0)
        let l:index = (l:index - 1) / 26
    endwhile
    return join(l:chars, '')
endfunction

function! s:to_roman(index) abort
    let l:rest = a:index
    let l:numerals = [
        \ [1000, 'm'],
        \ [900, 'cm'],
        \ [500, 'd'],
        \ [400, 'cd'],
        \ [100, 'c'],
        \ [90, 'xc'],
        \ [50, 'l'],
        \ [40, 'xl'],
        \ [10, 'x'],
        \ [9, 'ix'],
        \ [5, 'v'],
        \ [4, 'iv'],
        \ [1, 'i'],
        \ ]
    let l:parts = []
    for l:numeral in l:numerals
        while l:rest >= l:numeral[0]
            call add(l:parts, l:numeral[1])
            let l:rest -= l:numeral[0]
        endwhile
    endfor
    return join(l:parts, '')
endfunction

function! s:format_number_marker(depth, index) abort
    " g:amnesia_number_style: 'numeric'（既定・全深さ数字、GFM準拠）
    " または 'fancy'（1. -> a. -> i. とネストで切替。CommonMark/GFMでは
    " リストとして解釈されない点に注意）
    if get(g:, 'amnesia_number_style', 'numeric') !=# 'fancy'
        return string(a:index)
    endif

    let l:mode = a:depth % 3
    if l:mode == 0
        return string(a:index)
    endif
    if l:mode == 1
        return s:to_alpha(a:index)
    endif
    return s:to_roman(a:index)
endfunction

function! s:build_numbered_lines(lines) abort
    let l:entries = []
    let l:min_indent = -1
    let l:relative_indents = []

    for l:line in a:lines
        if l:line =~ '^\s*$'
            call add(l:entries, {'blank': 1, 'text': l:line})
        else
            let l:indent_info = s:count_indent_width(l:line, 'MDNumber')
            if has_key(l:indent_info, 'error')
                return {'error': l:indent_info.error}
            endif
            let l:min_indent = l:min_indent == -1 ? l:indent_info.width : min([l:min_indent, l:indent_info.width])
            " 既存のリストマーカー（箇条書き・チェックボックス・番号）は外して付け替える
            call add(l:entries, {
                \ 'indent': l:indent_info.width,
                \ 'body': s:parse_list_line(l:line).body,
                \ })
        endif
    endfor

    let l:numbered_lines = []
    let l:counters = {}
    let l:prev_depth = 0
    for l:entry in l:entries
        if !get(l:entry, 'blank', 0)
            let l:entry.relative_indent = l:entry.indent - l:min_indent
            call add(l:relative_indents, l:entry.relative_indent)
        endif
    endfor

    let l:unit = s:infer_indent_unit(l:relative_indents)
    for l:entry in l:entries
        if get(l:entry, 'blank', 0)
            call add(l:numbered_lines, l:entry.text)
            continue
        endif
        if l:entry.relative_indent % l:unit != 0
            return {'error': 'MDNumber found inconsistent indentation'}
        endif
        let l:depth = l:entry.relative_indent / l:unit
        if l:depth > l:prev_depth + 1
            return {'error': 'MDNumber does not allow skipping indentation levels'}
        endif
        let l:index = get(l:counters, l:depth, 0) + 1
        let l:counters[l:depth] = l:index
        for l:key in keys(l:counters)
            if str2nr(l:key) > l:depth
                call remove(l:counters, l:key)
            endif
        endfor
        let l:marker = s:format_number_marker(l:depth, l:index)
        " 選択範囲全体の基底インデント（min_indent）は保持する
        let l:indent = repeat(' ', l:min_indent + l:depth * l:unit)
        call add(l:numbered_lines, l:indent . l:marker . '. ' . l:entry.body)
        let l:prev_depth = l:depth
    endfor

    return {'lines': l:numbered_lines}
endfunction

function! s:split_csv_line(line) abort
    let l:cells = []
    let l:current = ''
    let l:in_quotes = 0
    let l:i = 0
    while l:i < len(a:line)
        let l:ch = a:line[l:i]
        if l:in_quotes
            if l:ch ==# '"'
                if l:i + 1 < len(a:line) && a:line[l:i + 1] ==# '"'
                    let l:current .= '"'
                    let l:i += 1
                else
                    let l:in_quotes = 0
                endif
            else
                let l:current .= l:ch
            endif
        else
            if l:ch ==# '"'
                let l:in_quotes = 1
            elseif l:ch ==# ','
                call add(l:cells, trim(l:current))
                let l:current = ''
            else
                let l:current .= l:ch
            endif
        endif
        let l:i += 1
    endwhile
    call add(l:cells, trim(l:current))
    return l:cells
endfunction

function! s:split_table_row(line) abort
    if stridx(a:line, "\t") >= 0
        return map(split(a:line, "\t", 1), 'trim(v:val)')
    endif
    return s:split_csv_line(a:line)
endfunction

" セル内の "|" はテーブル区切りと衝突するためエスケープする
function! s:escape_table_cell(cell) abort
    return substitute(a:cell, '|', '\\|', 'g')
endfunction

function! s:build_table_row(cells) abort
    return '| ' . join(map(copy(a:cells), 's:escape_table_cell(v:val)'), ' | ') . ' |'
endfunction

function! s:build_table_lines(rows) abort
    let l:max_cols = 0
    for l:row in a:rows
        let l:max_cols = max([l:max_cols, len(l:row)])
    endfor
    if l:max_cols == 0
        return []
    endif
    for l:row in a:rows
        while len(l:row) < l:max_cols
            call add(l:row, '')
        endwhile
    endfor
    let l:separator = repeat(['---'], l:max_cols)
    let l:table_lines = [
        \ s:build_table_row(a:rows[0]),
        \ s:build_table_row(l:separator)
        \ ]
    for l:i in range(1, len(a:rows) - 1)
        call add(l:table_lines, s:build_table_row(a:rows[l:i]))
    endfor
    return l:table_lines
endfunction

function! s:count_indent_width(line, command_name) abort
    let l:indent = matchstr(a:line, '^\s*')
    if stridx(l:indent, "\t") >= 0
        return {'error': a:command_name . ' does not support tabs in indentation'}
    endif
    return {'width': strlen(l:indent)}
endfunction

function! s:infer_indent_unit(relative_indents) abort
    let l:unit = -1
    for l:indent in a:relative_indents
        if l:indent > 0
            let l:unit = l:unit == -1 ? l:indent : min([l:unit, l:indent])
        endif
    endfor
    return l:unit > 0 ? l:unit : 1
endfunction

function! s:build_tree_lines(lines) abort
    let l:entries = []
    let l:min_indent = -1
    let l:relative_indents = []

    for l:line in a:lines
        if l:line !~ '^\s*$'
            let l:indent_info = s:count_indent_width(l:line, 'IndentTree')
            if has_key(l:indent_info, 'error')
                return {'error': l:indent_info.error}
            endif
            let l:indent = l:indent_info.width
            let l:min_indent = l:min_indent == -1 ? l:indent : min([l:min_indent, l:indent])
            call add(l:entries, {
                \ 'indent': l:indent,
                \ 'text': trim(l:line),
                \ })
        endif
    endfor

    if empty(l:entries)
        return {'error': 'IndentTree requires at least one non-empty line'}
    endif

    for l:entry in l:entries
        let l:entry.relative_indent = l:entry.indent - l:min_indent
        call add(l:relative_indents, l:entry.relative_indent)
    endfor

    let l:unit = s:infer_indent_unit(l:relative_indents)
    for l:entry in l:entries
        if l:entry.relative_indent % l:unit != 0
            return {'error': 'IndentTree found inconsistent indentation'}
        endif
        let l:entry.depth = l:entry.relative_indent / l:unit
    endfor

    if l:entries[0].depth != 0
        return {'error': 'IndentTree requires the first item to start at the base indentation'}
    endif

    for l:i in range(1, len(l:entries) - 1)
        let l:prev_depth = l:entries[l:i - 1].depth
        let l:depth = l:entries[l:i].depth
        if l:depth > l:prev_depth + 1
            return {'error': 'IndentTree does not allow skipping indentation levels'}
        endif
    endfor

    let l:tree_lines = []
    let l:ancestor_last = {}
    for l:i in range(0, len(l:entries) - 1)
        let l:entry = l:entries[l:i]
        let l:is_last = 1
        for l:j in range(l:i + 1, len(l:entries) - 1)
            let l:next_depth = l:entries[l:j].depth
            if l:next_depth == l:entry.depth
                let l:is_last = 0
                break
            endif
            if l:next_depth < l:entry.depth
                break
            endif
        endfor

        let l:prefix_parts = []
        if l:entry.depth >= 2
            " 列cは深さc+1の祖先に対応（深さ0の根は罫線列を持たない）
            for l:depth in range(0, l:entry.depth - 2)
                call add(l:prefix_parts, get(l:ancestor_last, l:depth + 1, 0) ? '    ' : '│   ')
            endfor
        endif
        if l:entry.depth > 0
            call add(l:prefix_parts, l:is_last ? '└── ' : '├── ')
        endif

        call add(l:tree_lines, join(l:prefix_parts, '') . l:entry.text)
        let l:ancestor_last[l:entry.depth] = l:is_last
    endfor

    return {'lines': l:tree_lines}
endfunction

" コードブロックを挿入
function! amnesia#code_block(opts, ...) abort
    let l:parsed = s:parse_command_args(a:0 > 0 ? a:1 : '', 'MDCode')
    if has_key(l:parsed, 'error')
        call s:error(l:parsed.error)
        return
    endif

    let l:code_spec = s:build_code_block_spec(l:parsed.args)
    if has_key(l:code_spec, 'error')
        call s:error(l:code_spec.error)
        return
    endif
    let l:lang = l:code_spec.lang

    let l:processed = s:process_line_range(
        \ {lines -> s:process_code_block(lines, l:lang)},
        \ a:opts,
        \ {start_line -> cursor(start_line + 1, 1)}
        \ )
    if l:processed
        return
    endif

    " 範囲なし：空行ならその場に、本文のある行ならその下にブロックを挿入する
    " （行の途中で分断すると "a```" のようにフェンスとして成立しなくなるため）
    let l:line_num = line('.')
    if s:is_blank(getline(l:line_num))
        call setline(l:line_num, '```' . l:lang)
        call append(l:line_num, ['', '```'])
        call s:move_cursor_and_startinsert(l:line_num + 1, 0)
    else
        call append(l:line_num, ['```' . l:lang, '', '```'])
        call s:move_cursor_and_startinsert(l:line_num + 2, 0)
    endif
endfunction

" 包む対象にフェンス行が含まれる場合は、それより長いフェンスを使う
function! s:code_fence(lines) abort
    let l:longest = 2
    for l:line in a:lines
        let l:longest = max([l:longest, strlen(matchstr(l:line, '^\s*\zs`\{3,}'))])
    endfor
    return repeat('`', l:longest + 1)
endfunction

function! s:process_code_block(lines, lang) abort
    let l:fence = s:code_fence(a:lines)
    return [l:fence . a:lang] + a:lines + [l:fence]
endfunction

" 見出し（MDH1〜MDH6）を設定
function! amnesia#heading(level, opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDH' . a:level)
        return
    endif
    let l:level = a:level
    let l:processed = s:process_visual_selection_lines(
        \ {lines -> map(copy(lines), {_, line -> s:normalize_heading_line(line, l:level)})},
        \ a:opts
        \ )
    if !l:processed
        call s:transform_current_line({line -> s:normalize_heading_line(line, l:level)})
    endif
endfunction

" 行単位コマンド共通：範囲（ビジュアル選択 / Ex 範囲）があればその行全体へ、
" なければカーソル行へ Fn（行リスト -> 行リスト）を適用する
function! s:apply_line_command(Fn, opts) abort
    if !s:process_line_range(a:Fn, a:opts)
        let l:line_num = line('.')
        call s:replace_lines(l:line_num, l:line_num, a:Fn([getline(l:line_num)]))
        call cursor(l:line_num, 1)
    endif
endfunction

" 箇条書きを挿入
function! amnesia#bullet(opts) abort
    call s:apply_line_command({lines -> s:toggle_list_lines(lines, 'bullet', 0)}, a:opts)
endfunction

" チェックボックスを挿入
function! amnesia#checkbox(opts) abort
    call s:apply_line_command({lines -> s:toggle_list_lines(lines, 'check', 0)}, a:opts)
endfunction

" 完了済みチェックボックスを挿入
function! amnesia#checkbox_done(opts) abort
    call s:apply_line_command({lines -> s:toggle_list_lines(lines, 'check', 1)}, a:opts)
endfunction

" 引用を挿入
function! amnesia#quote(opts) abort
    call s:apply_line_command(function('s:toggle_quote_lines'), a:opts)
endfunction

" 番号付きリストを挿入
function! amnesia#numbered(opts) abort
    let l:has_range = get(a:opts, 'range', 0) > 0
    let l:start_line = l:has_range ? a:opts.line1 : line('.')
    let l:end_line = l:has_range ? a:opts.line2 : line('.')
    let l:lines = getline(l:start_line, l:end_line)

    if s:all_non_blank_numbered(l:lines)
        " 非空行がすべて既に番号付きなら、トグル解除として番号を外す
        let l:new_lines = s:strip_numbered_lines(l:lines)
    elseif !l:has_range
        " カーソル行のみ：インデント（タブ含む）はそのままに "1." を付ける
        let l:item = s:parse_list_line(l:lines[0])
        let l:new_lines = [l:item.indent . '1. ' . l:item.body]
    else
        let l:numbered_result = s:build_numbered_lines(l:lines)
        if has_key(l:numbered_result, 'error')
            call s:error(l:numbered_result.error)
            return
        endif
        let l:new_lines = l:numbered_result.lines
    endif

    call s:replace_lines(l:start_line, l:end_line, l:new_lines)
    call cursor(l:start_line, 1)
endfunction

function! s:all_non_blank_numbered(lines) abort
    let l:has_non_blank = 0
    for l:line in a:lines
        if !s:is_blank(l:line)
            let l:has_non_blank = 1
            if s:parse_list_line(l:line).kind !=# 'number'
                return 0
            endif
        endif
    endfor
    return l:has_non_blank
endfunction

function! s:strip_numbered_lines(lines) abort
    let l:result = []
    for l:line in a:lines
        if s:is_blank(l:line)
            call add(l:result, l:line)
        else
            let l:item = s:parse_list_line(l:line)
            call add(l:result, l:item.indent . l:item.body)
        endif
    endfor
    return l:result
endfunction

" 太字を挿入
function! amnesia#bold(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDBold') || s:reject_blockwise_visual(a:opts, 'MDBold')
        return
    endif
    if !s:process_visual_selection({lines -> s:process_wrapping(lines, '**', '**')}, a:opts)
        call s:insert_template_and_focus('****', -2)
    endif
endfunction

" 斜体を挿入
function! amnesia#italic(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDItalic') || s:reject_blockwise_visual(a:opts, 'MDItalic')
        return
    endif
    if !s:process_visual_selection({lines -> s:process_wrapping(lines, '*', '*')}, a:opts)
        call s:insert_template_and_focus('**', -1)
    endif
endfunction

" インラインコードを挿入
function! amnesia#inline_code(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDInlineCode') || s:reject_blockwise_visual(a:opts, 'MDInlineCode')
        return
    endif
    if !s:process_visual_selection({lines -> s:process_wrapping(lines, '`', '`')}, a:opts)
        call s:insert_template_and_focus('``', -1)
    endif
endfunction

" 打ち消し線を挿入
function! amnesia#strike(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDStrike') || s:reject_blockwise_visual(a:opts, 'MDStrike')
        return
    endif
    if !s:process_visual_selection({lines -> s:process_wrapping(lines, '~~', '~~')}, a:opts)
        call s:insert_template_and_focus('~~~~', -2)
    endif
endfunction

" ハイライトを挿入
function! amnesia#highlight(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDHighlight') || s:reject_blockwise_visual(a:opts, 'MDHighlight')
        return
    endif
    if !s:process_visual_selection({lines -> s:process_wrapping(lines, '==', '==')}, a:opts)
        call s:insert_template_and_focus('====', -2)
    endif
endfunction

" link と image は "[primary](url)" 形式の挿入・選択変換・トグルという
" 同一の骨格を持つため、種別ごとの差分（プレフィックス・キー名・正規表現・
" リンク先の判定・トグル時にどちらのグループを残すか）だけを spec として
" 渡して共有する
function! s:link_kind() abort
    return {
        \ 'cmd': 'MDLink',
        \ 'prefix': '',
        \ 'primary_key': 'text',
        \ 'parse_basic': function('s:parse_basic_link'),
        \ 'is_target': function('s:is_url'),
        \ 'toggle_group': 1,
        \ }
endfunction

function! s:image_kind() abort
    return {
        \ 'cmd': 'MDImage',
        \ 'prefix': '!',
        \ 'primary_key': 'alt',
        \ 'parse_basic': function('s:parse_basic_image'),
        \ 'is_target': function('s:is_image_target'),
        \ 'toggle_group': 2,
        \ }
endfunction

" 選択行を変換する。戻り値の focus は変換後にカーソルを移す空欄
" （'primary' / 'url' / ''）、primary は "[...]" に入れたテキスト
function! s:process_bracket_lines(kind, lines) abort
    if len(a:lines) == 1
        let l:match = a:kind.parse_basic(a:lines[0])
        if len(l:match) > 0
            return {'lines': [l:match[a:kind.toggle_group]], 'focus': '', 'primary': ''}
        endif
    endif
    let l:selected = s:get_selection_text(a:lines)
    if empty(l:selected)
        return {'lines': a:lines, 'focus': '', 'primary': ''}
    endif
    if a:kind.is_target(l:selected)
        return {'lines': [a:kind.prefix . '[](' . l:selected . ')'], 'focus': 'primary', 'primary': ''}
    endif
    return {'lines': [a:kind.prefix . '[' . l:selected . ']()'], 'focus': 'url', 'primary': l:selected}
endfunction

function! s:insert_bracket(opts, raw_args, kind) abort
    if s:reject_explicit_line_range(a:opts, a:kind.cmd) || s:reject_blockwise_visual(a:opts, a:kind.cmd)
        return
    endif

    let l:parsed = s:parse_command_args(a:raw_args, a:kind.cmd)
    if has_key(l:parsed, 'error')
        call s:error(l:parsed.error)
        return
    endif

    let l:spec = s:build_bracket_insert_spec(a:kind, l:parsed.args)
    if has_key(l:spec, 'error')
        call s:error(l:spec.error)
        return
    endif
    if !empty(l:spec)
        let l:start_col = col('.') - 1
        call s:insert_at_cursor(a:kind.prefix . '[' . l:spec.primary . '](' . l:spec.url . ')')
        if !empty(l:spec.focus)
            call s:focus_bracket(line('.'), l:start_col, a:kind, l:spec.primary, l:spec.focus)
        endif
        return
    endif

    if s:has_visual_selection(a:opts)
        let [start_line, end_line, lines, prefix, suffix] = s:get_visual_selection()
        let l:result = s:process_bracket_lines(a:kind, lines)
        let l:new_lines = l:result.lines
        if len(l:new_lines) > 0
            let l:new_lines[0] = prefix . l:new_lines[0]
            let l:new_lines[-1] .= suffix
            call s:replace_lines(start_line, end_line, l:new_lines)
            if !empty(l:result.focus)
                call s:focus_bracket(start_line, strlen(prefix), a:kind, l:result.primary, l:result.focus)
            else
                call cursor(start_line, 1)
            endif
        endif
        return
    endif

    let l:start_col = col('.') - 1
    call s:insert_at_cursor(a:kind.prefix . '[]()')
    call s:focus_bracket(line('.'), l:start_col, a:kind, '', 'primary')
endfunction

" リンクを挿入
function! amnesia#link(opts, ...) abort
    call s:insert_bracket(a:opts, a:0 > 0 ? a:1 : '', s:link_kind())
endfunction

" 画像を挿入
function! amnesia#image(opts, ...) abort
    call s:insert_bracket(a:opts, a:0 > 0 ? a:1 : '', s:image_kind())
endfunction

" 水平線をカーソル行の下に挿入する。本文の直下に "---" を置くと直前の行が
" Setext 記法の見出し（H2）として解釈されるため、非空行の下では空行を挟む
function! amnesia#hr(opts) abort
    if get(a:opts, 'range', 0) > 0
        call s:error('MDHR does not support line ranges')
        return
    endif
    let l:line_num = line('.')
    let l:new_lines = s:is_blank(getline(l:line_num)) ? ['---'] : ['', '---']
    call append(l:line_num, l:new_lines)
    call cursor(l:line_num + len(l:new_lines), 1)
endfunction

" MDCode の言語名補完
function! amnesia#complete_lang(arglead, cmdline, cursorpos) abort
    let l:langs = ['bash', 'c', 'cpp', 'csharp', 'css', 'dart', 'diff', 'dockerfile',
        \ 'go', 'html', 'java', 'javascript', 'json', 'kotlin', 'lua', 'makefile',
        \ 'markdown', 'mermaid', 'php', 'powershell', 'python', 'ruby', 'rust',
        \ 'scss', 'sh', 'sql', 'swift', 'toml', 'typescript', 'vim', 'xml', 'yaml', 'zsh']
    return filter(l:langs, {_, val -> stridx(val, a:arglead) == 0})
endfunction

" テーブルを挿入
function! amnesia#table(opts) abort
    if get(a:opts, 'range', 0) > 0
        " 空行だけの範囲は変換結果が空になり、行が削除されてしまうため拒否する
        if empty(filter(getline(a:opts.line1, a:opts.line2), {_, line -> !s:is_blank(line)}))
            call s:error('MDTable requires at least one non-empty line')
            return
        endif
        call s:process_line_range(function('s:process_table'), a:opts)
        return
    endif

    " 範囲なし：雛形をカーソル行の下に挿入し、先頭セルへカーソルを移す
    let l:line_num = line('.')
    let l:table_lines = [
        \ '| Header1 | Header2 |',
        \ '| ------- | ------- |',
        \ '| Cell1   | Cell2   |'
        \ ]
    if !s:is_blank(getline(l:line_num))
        call insert(l:table_lines, '', 0)
    endif
    call append(l:line_num, l:table_lines)
    call cursor(l:line_num + len(l:table_lines) - 2, 3)
endfunction

function! s:process_table(lines) abort
    let l:rows = []
    for l:line in a:lines
        if l:line !~ '^\s*$'
            call add(l:rows, s:split_table_row(l:line))
        endif
    endfor
    return s:build_table_lines(l:rows)
endfunction

" バッファ内の既存脚注（[^数字]）から最大番号を探す。手書きの名前付き
" 脚注（[^note] 等）は数字ではないため無視される
function! s:find_max_footnote_number() abort
    let l:max = 0
    for l:line in getline(1, '$')
        let l:start = 0
        while 1
            let l:pos = match(l:line, '\[\^\d\+\]', l:start)
            if l:pos < 0
                break
            endif
            let l:max = max([l:max, str2nr(matchstr(l:line, '\d\+', l:pos))])
            let l:start = l:pos + 1
        endwhile
    endfor
    return l:max
endfunction

function! s:focus_end_of_line_insert(line_num) abort
    call cursor(a:line_num, len(getline(a:line_num)) + 1)
    startinsert!
endfunction

" 脚注を挿入
function! amnesia#footnote(opts) abort
    if s:reject_explicit_line_range(a:opts, 'MDFootnote') || s:reject_blockwise_visual(a:opts, 'MDFootnote')
        return
    endif

    let l:num = s:find_max_footnote_number() + 1
    if !s:process_visual_selection({lines -> s:process_footnote(lines, l:num)}, a:opts)
        call s:insert_at_cursor('[^' . l:num . ']')
        let l:last_line = line('$')
        call append(l:last_line, ['', '[^' . l:num . ']: '])
        call s:focus_end_of_line_insert(l:last_line + 2)
    endif
endfunction

function! s:process_footnote(lines, num) abort
    let l:text = s:get_selection_text(a:lines)
    " 脚注定義を文書末尾に追加
    let l:last_line = line('$')
    call append(l:last_line, ['', '[^' . a:num . ']: ' . l:text])
    return ['[^' . a:num . ']']
endfunction

function! amnesia#indent_tree(opts) abort
    if get(a:opts, 'range', 0) == 0
        call s:error('IndentTree requires a selected line range')
        return
    endif

    let start_line = a:opts.line1
    let end_line = a:opts.line2
    let lines = getline(start_line, end_line)
    let l:tree_result = s:build_tree_lines(lines)
    if has_key(l:tree_result, 'error')
        call s:error(l:tree_result.error)
        return
    endif

    let l:tree_lines = l:tree_result.lines
    call s:replace_lines(start_line, end_line, l:tree_lines)
    call cursor(start_line, 1)
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
