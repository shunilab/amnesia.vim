" MDLink / MDImage 引数パーサとカーソル位置の回帰テスト

function! s:run(cmd) abort
    %delete _
    call setline(1, [''])
    call cursor(1, 1)
    execute a:cmd
    stopinsert
    return getline(1)
endfunction

" 語中のアポストロフィは引用符として扱わない
call assert_equal("[Bob's](https://x.test)", s:run("MDLink Bob's https://x.test"))

" 先頭の引用符は従来どおり引用として働き、\ でエスケープできる
call assert_equal('[foo bar](https://x.test)', s:run('MDLink "foo bar" https://x.test'))
call assert_equal('[foo bar](https://x.test)', s:run('MDLink foo\ bar https://x.test'))
call assert_equal('[say "hi"](https://x.test)', s:run('MDLink "say \"hi\"" https://x.test'))

" パスのバックスラッシュは保持する
call assert_equal('![alt](C:\img\a.png)', s:run('MDImage alt C:\img\a.png'))

" 閉じていない引用符はコマンド名付きのエラーになり、バッファを変更しない
call assert_equal('', s:run('MDImage "foo'))

" MDImage: 単一引数が相対パスや画像ファイル名ならリンク先として扱う
call assert_equal('![](./a.png)', s:run('MDImage ./a.png'))
call assert_equal('![](photo.JPG)', s:run('MDImage photo.JPG'))
call assert_equal('![logo]()', s:run('MDImage logo'))
" MDLink は従来どおり URL のみをリンク先とみなす
call assert_equal('[./a.png]()', s:run('MDLink ./a.png'))

" カーソルはテキスト中の "(" ではなく、空欄側の括弧内に入る
%delete _
call setline(1, [''])
call cursor(1, 1)
MDLink "foo (bar)"
call assert_equal('[foo (bar)]()', getline(1))
call assert_equal(13, col('.'))
stopinsert

%delete _
call setline(1, [''])
call cursor(1, 1)
MDImage https://x.test/a.png
call assert_equal('![](https://x.test/a.png)', getline(1))
call assert_equal(3, col('.'))
stopinsert

" ビジュアル選択でも同様に空欄側へ入る
%delete _
xmap <buffer> gg <Plug>(amnesia-link)
call setline(1, ['see foo (bar) now'])
exe "normal 0wvf)gg"
call assert_equal('see [foo (bar)]() now', getline(1))
" :normal は終了時に挿入モードを抜けるため、カーソルは挿入位置（17桁目 = ")"）
" から1つ左の "(" （16桁目）に戻る。テキスト中の "(" は10桁目
call assert_equal(16, col('.'))
stopinsert
