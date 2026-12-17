" MDNumber: 英単語+ピリオドで始まる文を番号付き行と誤認して本文を消さない

%delete _
call setline(1, ['Yes. I agree.'])
call cursor(1, 1)
MDNumber
call assert_equal('1. Yes. I agree.', getline(1))
MDNumber
call assert_equal('Yes. I agree.', getline(1))

%delete _
call setline(1, ['Note. foo', 'bar'])
1,2MDNumber
call assert_equal(['1. Note. foo', '2. bar'], getline(1, '$'))

" fancy 指定時は自身が生成する a. / i. をトグル解除できる
%delete _
let g:amnesia_number_style = 'fancy'
call setline(1, ['one', '  two', '    three'])
1,3MDNumber
call assert_equal(['1. one', '  a. two', '    i. three'], getline(1, '$'))
1,3MDNumber
call assert_equal(['one', '  two', '    three'], getline(1, '$'))
" fancy でも長い英単語は番号とみなさない
%delete _
call setline(1, ['Hello. World'])
call cursor(1, 1)
MDNumber
call assert_equal('1. Hello. World', getline(1))
unlet g:amnesia_number_style

" 選択範囲全体の基底インデントは保持する
%delete _
call setline(1, ['  a', '    b', '  c'])
1,3MDNumber
call assert_equal(['  1. a', '    1. b', '  2. c'], getline(1, '$'))

" カーソル行のみの場合はタブインデントでも付与できる
%delete _
call setline(1, ["\tfoo"])
call cursor(1, 1)
MDNumber
call assert_equal("\t1. foo", getline(1))
