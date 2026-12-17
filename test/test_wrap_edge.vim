" インライン系ラップの境界ケースの回帰テスト

" `**bold**` への MDItalic は格下げせず `***bold***` にし、再実行で戻る
%delete _
xmap <buffer> gg <Plug>(amnesia-italic)
call setline(1, ['**bold**'])
exe "normal 0v$gg"
call assert_equal('***bold***', getline(1))
exe "normal 0v$gg"
call assert_equal('**bold**', getline(1))

%delete _
call setline(1, ['*it*'])
exe "normal 0v$gg"
call assert_equal('it', getline(1))

" `***x***` への MDBold は太字だけを外す
%delete _
xmap <buffer> gg <Plug>(amnesia-bold)
call setline(1, ['***x***'])
exe "normal 0v$gg"
call assert_equal('*x*', getline(1))

" selection=exclusive でも選択より1文字多くラップしない
set selection=exclusive
%delete _
call setline(1, ['abc def'])
exe "normal 0viwgg"
call assert_equal('**abc** def', getline(1))

%delete _
call setline(1, ['abc def', 'ghi jkl'])
exe "normal 0wvjgg"
call assert_equal(['abc **def**', '**ghi **jkl'], getline(1, '$'))

" exclusive でも開始=終了の選択はその1文字を対象にする
%delete _
call setline(1, ['abc'])
exe "normal 0vgg"
call assert_equal('**a**bc', getline(1))

" マルチバイト文字でも行末まで正しく選択される
%delete _
call setline(1, ['あい うえ'])
exe "normal 0wv$gg"
call assert_equal('あい **うえ**', getline(1))
set selection&

%delete _
call setline(1, ['あい うえ'])
exe "normal 0wv$gg"
call assert_equal('あい **うえ**', getline(1))
