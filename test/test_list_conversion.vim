" リスト種別の相互変換と、範囲トグルの判定（全行付与済みなら解除・
" そうでなければ全行を揃える）の回帰テスト

" 他種のマーカーは二重にせず付け替える
%delete _
call setline(1, ['- [ ] a'])
1MDBullet
call assert_equal('- a', getline(1))

%delete _
call setline(1, ['1. a'])
1MDBullet
call assert_equal('- a', getline(1))

%delete _
call setline(1, ['1. a'])
1MDCheck
call assert_equal('- [ ] a', getline(1))

%delete _
call setline(1, ['- a', '- [x] b', 'c'])
1,3MDNumber
call assert_equal(['1. a', '2. b', '3. c'], getline(1, '$'))

" "*" / "+" も箇条書きとして認識する
%delete _
call setline(1, ['* a', '+ b'])
1,2MDBullet
call assert_equal(['a', 'b'], getline(1, '$'))

%delete _
call setline(1, ['* a'])
1MDCheck
call assert_equal('- [ ] a', getline(1))

" 混在した範囲は行ごとに反転せず、全行を付与側へ揃える
%delete _
call setline(1, ['- a', 'b', '', '  c'])
1,4MDBullet
call assert_equal(['- a', '- b', '', '  - c'], getline(1, '$'))
1,4MDBullet
call assert_equal(['a', 'b', '', '  c'], getline(1, '$'))

%delete _
call setline(1, ['- [ ] a', '- [x] b', 'c'])
1,3MDCheckDone
call assert_equal(['- [x] a', '- [x] b', '- [x] c'], getline(1, '$'))
1,3MDCheck
call assert_equal(['- [ ] a', '- [ ] b', '- [ ] c'], getline(1, '$'))
1,3MDCheck
call assert_equal(['a', 'b', 'c'], getline(1, '$'))

" "[x](url)" のようなリンク行をチェックボックスと誤認しない
%delete _
call setline(1, ['[x](http://a.test)'])
1MDCheck
call assert_equal('- [ ] [x](http://a.test)', getline(1))

" `**bold**` で始まる行や水平線を箇条書きと誤認しない
%delete _
call setline(1, ['**bold** text'])
1MDBullet
call assert_equal('- **bold** text', getline(1))
