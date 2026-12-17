" MDCode / MDHR / MDTable の挿入位置に関する回帰テスト

" MDCode: 本文のある行では行を分断せず、その下にブロックを挿入する
%delete _
call setline(1, ['abc', 'AFTER'])
call cursor(1, 2)
MDCode python
stopinsert
call assert_equal(['abc', '```python', '', '```', 'AFTER'], getline(1, '$'))
call assert_equal(3, line('.'))

" MDCode: 空行ではその場に挿入する
%delete _
call setline(1, ['', 'AFTER'])
call cursor(1, 1)
MDCode
stopinsert
call assert_equal(['```', '', '```', 'AFTER'], getline(1, '$'))
call assert_equal(2, line('.'))

" MDCode: 包む対象にフェンスが含まれる場合は、より長いフェンスを使う
%delete _
call setline(1, ['```vim', 'x', '```'])
1,3MDCode markdown
call assert_equal(['````markdown', '```vim', 'x', '```', '````'], getline(1, '$'))

" MDHR: 本文の直下では空行を挟む（Setext 見出し化を防ぐ）
%delete _
call setline(1, ['para', 'AFTER'])
call cursor(1, 1)
MDHR
call assert_equal(['para', '', '---', 'AFTER'], getline(1, '$'))
call assert_equal(3, line('.'))

%delete _
call setline(1, ['para', ''])
call cursor(2, 1)
MDHR
call assert_equal(['para', '', '---'], getline(1, '$'))

" MDTable: 雛形はカーソル行の下に挿入し、先頭セルへカーソルを移す
%delete _
call setline(1, ['text', 'AFTER'])
call cursor(1, 1)
MDTable
call assert_equal(
    \ ['text', '', '| Header1 | Header2 |', '| ------- | ------- |', '| Cell1   | Cell2   |', 'AFTER'],
    \ getline(1, '$'))
call assert_equal([3, 3], [line('.'), col('.')])

" MDTable: 空行だけの範囲は行を削除せずエラーにする
%delete _
call setline(1, ['', '', 'AFTER'])
1,2MDTable
call assert_equal(['', '', 'AFTER'], getline(1, '$'))
