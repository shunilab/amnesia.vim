" ノーマルモードの <Plug> マッピングとカウントの回帰テスト

" Ex 範囲に対応するコマンドは、カウントをカーソル行からの行数として受け取る
%delete _
nmap <buffer> gb <Plug>(amnesia-bullet)
call setline(1, ['a', 'b', 'c'])
call cursor(1, 1)
normal 2gb
call assert_equal(['- a', '- b', 'c'], getline(1, '$'))

" 非対応のコマンドはカウントを無視してカーソル行に作用する（エラーにしない）
%delete _
nmap <buffer> gh <Plug>(amnesia-h1)
call setline(1, ['a', 'b', 'c'])
call cursor(1, 1)
normal 2gh
call assert_equal(['# a', 'b', 'c'], getline(1, '$'))

%delete _
nmap <buffer> gr <Plug>(amnesia-hr)
call setline(1, ['', 'b'])
call cursor(1, 1)
normal 2gr
call assert_equal(['', '---', 'b'], getline(1, '$'))
