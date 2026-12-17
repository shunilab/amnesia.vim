" MDQuote: 範囲トグルの判定と、段落をまたぐ引用の回帰テスト

" 非空行に挟まれた空行にも ">" を付け、1つの引用ブロックにする
" （範囲の先頭・末尾の空行には付けない）
%delete _
call setline(1, ['', 'a', '', 'b', ''])
1,5MDQuote
call assert_equal(['', '> a', '>', '> b', ''], getline(1, '$'))
1,5MDQuote
call assert_equal(['', 'a', '', 'b', ''], getline(1, '$'))

" 混在した範囲は未引用の行にだけ付与する（引用済みの行を二重にしない）
%delete _
call setline(1, ['> a', 'b'])
1,2MDQuote
call assert_equal(['> a', '> b'], getline(1, '$'))
