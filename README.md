# shazo（写像）

Shiki Edition 2026 向けの SQLite マッピングとマイグレーションのライブラリです。
[設備と予約の例](examples/schema/src/main.shiki)では、同じ列定義から Shiki のレコード、型付きの操作関数、`std.db` 用の名前付き SQL を生成します。

## 導入

[Shiki CLI 0.14.1](https://github.com/ks250206/shiki-lang/releases/tag/v0.14.1) で動作確認しています。
開発から実行まで Python は不要です。生成用スクリプトには Bash、マイグレーションには追加で `sqlite3` CLI（`-json` 対応版）、サンプルの依存取得には Git を使います。

アプリと同じ親ディレクトリにこのリポジトリを置き、アプリ側で実行します。

```sh
shiki add shazo --path ../shazo
```

## 予約サンプルを試す

このリポジトリのルートで実行します。サンプルは固定 ID を書き込むので、実行ごとに新しい一時ディレクトリを使ってください。
ポリシー内の `app.sqlite3` はポリシーファイルのあるディレクトリを基準に解決されます。

```sh
tmp=$(mktemp -d)
scripts/generate.sh "$tmp"
scripts/migrate.sh "$tmp/app.sqlite3" pending
scripts/migrate.sh "$tmp/app.sqlite3" up 1  # 初期テーブルを作成、1件
scripts/migrate.sh "$tmp/app.sqlite3" up    # note 列を追加、1件
scripts/migrate.sh "$tmp/app.sqlite3" up    # 適用済み、0件
shiki run examples/booking --locked --policy "$tmp/policy.json"
```

```text
顕微鏡 O'Brien の予約
rollback OK
GET /bookings/:id OK
```

[予約アプリ](examples/booking/src/main.shiki)は [michi](https://github.com/ks250206/michi) を使い、プロセス内で `GET /bookings/:id` の 200・404・400 を検証します。待ち受けポートは開きません。

## スキーマの変更

1. [examples/schema/src/main.shiki](examples/schema/src/main.shiki) の `bindings()` で現在の列を定義し、`migrations()` の末尾に新しい番号と変更 SQL を追加します。
2. `scripts/generate.sh` で [models.shiki](examples/booking/src/models.shiki) と [policy.json](examples/booking/policy.json) を再生成します。生成物は両方コミットします。
3. `scripts/migrate.sh DATABASE pending` で未適用一覧を確認し、`scripts/migrate.sh DATABASE up` でまとめて適用します。上限のバージョン番号も指定できます。

`shazo.Table` には NULL を許さない単一の主キーと、1 列以上の更新可能な列を指定します。
テーブル名・列名・型名には英字で始まる英数字とアンダースコアを使い、Shiki の予約語を避けます。

| Kind | Shiki |
| --- | --- |
| Whole | Int |
| Real | F64 |
| Str | String |
| Flag | Bool |
| Blob | Array[Int] |

列に `.optional()` を付けると `Option[T]` になり、`None` が SQL の `NULL` に対応します。
`shazo.generate` は各テーブルの `_insert`、`_get`、`_update`、`_delete` を生成します。
値はすべてプレースホルダーに束縛されます。`shazo.transaction` はコールバックが `Ok` を返すとコミットし、`Err` を返すとロールバックして元のエラーを返します。

```shiki
async fn lookup(tx: DbTransaction) -> Result[Array[models.Slot], db.DbError] effects { Async, Database } {
  await models.schedule(tx, Some(2), 10, 0)
}
```

`await shazo.transaction("app", lookup)` は設備 2 の予約に設備名を結合し、開始時刻の降順、同時刻なら主キーの昇順で先頭の 10 件を取得します。
`Listing` は 1 列の等価条件（`None` で全件）、並び順、件数、オフセットと、任意の 1 テーブルから 1 列を取り出す内部結合に対応します。

## マイグレーションと検証

[Shiki の DB ポリシー](https://ks250206.github.io/shiki-lang/guide/database/) にはアプリ用の読み書きだけを登録します。
Shiki が履歴の照合と適用 SQL の生成を行い、`sqlite3 -bail` が DDL と履歴の記録を同じトランザクションで実行します。
`shazo_history` に番号・名前・SQL の SHA-256・適用時刻を記録し、適用済みの定義が変わっていたら停止します。
マイグレーションには信頼できる SQL のみを記述し、トランザクション制御や CLI のドットコマンドは含めないでください。
現在の実行先は SQLite です。プレースホルダーや SQL 方言は [src/sqlite.shiki](src/sqlite.shiki) にまとめています。

`scripts/check.sh` で CI と同じ検証を実行できます。整形、型チェック、lint、単体テスト、生成物の差分に加え、一時 DB で既存行の保持、NULL の往復、再適用、書き込みと DDL のロールバック、サンプルの出力を確認します。

## michi の dispatch とトランザクション

[予約例](examples/booking/src/main.shiki) の GET は `table.select` の結果を手動で分岐します。POST は `michi.app` に `guard.require` を登録し、認可後だけ `michi.dispatch` が `apply_change` を呼びます。例の `CanEdit` はアプリが判定した権限を固定値で再現します。

書き込み側の関数には `Async, Database` が必要です。呼び出し元は共通ミドルウェアのため Clock・Network・Console も宣言します。ホストには [policy.json](examples/booking/policy.json) の SQLite 接続 `app` と名前付き SQL を許可します。例はソケットを開きません。HTTP 依存はサンプル内に限定しています。

`scripts/check.sh` は一時 DB を使い、拒否時は予約 25 がなく、成功後は保存され、処理エラーで削除した予約 21 はロールバック後も読めることを確認します。

## ライセンス

[MIT](LICENSE)。変更点は [CHANGELOG.md](CHANGELOG.md) に記録します。
