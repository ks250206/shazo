---
title: マイグレーション
description: Migration と shazo_history による SHA-256 履歴照合、単一トランザクション適用 SQL の生成、および scripts/migrate.sh の運用方法を解説します。
---

Shazo は、アプリケーション実行時の DB ポリシーに読み書き（DML / SELECT）だけを許可し、スキーマ変更（DDL）をマイグレーション手順として分離する設計を採っています。

Shiki 側のライブラリ関数が履歴の整合性検証と適用用 SQL の生成を担当し、実際の実行は `sqlite3 -bail` または `psql -v ON_ERROR_STOP=1` が単一のトランザクションで行います。

## マイグレーションの定義

各マイグレーションは `shazo.Migration` 構造体で表し、バージョン番号の昇順に並べた配列（計画）として管理します。

```shiki
fn migrations() -> Array[shazo.Migration] {
  [
    shazo.Migration {
      version: 1,
      name: "create equipment and bookings",
      sql: "CREATE TABLE equipment(id INTEGER PRIMARY KEY, name TEXT NOT NULL);\nCREATE TABLE bookings(id INTEGER PRIMARY KEY, equipment_id INTEGER NOT NULL REFERENCES equipment(id), starts_at INTEGER NOT NULL);",
    },
    shazo.Migration {
      version: 2,
      name: "add booking note",
      sql: "ALTER TABLE bookings ADD COLUMN note TEXT;",
    },
  ]
}
```

### 記述時のルールと注意点

- `version` は **1 以上の単調増加する整数**（前の要素より厳密に大きい値）でなければなりません。
- `name` と `sql` は前後の空白を除いて空であってはなりません。
- **信頼できる SQL のみ**を記述してください。
- `sql` の中にトランザクション制御文（`BEGIN`・`COMMIT`・`ROLLBACK`）、`sqlite3` のドットコマンド（`.read` など）、`psql` のバックスラッシュコマンド（`\i` など）を含めないでください。トランザクション制御は Shazo が自動で付与します。

## 履歴の照合（`shazo.pending`）

データベースから読み込んだ適用済み履歴（`Array[shazo.Applied]`）と計画（`Array[shazo.Migration]`）を `shazo.pending(plan, history)` に渡すと、未適用マイグレーションの配列が返ります。

```shiki
let history = Json.decode[Array[shazo.Applied]](args.get(2).unwrap_or("[]"))?
let todo = shazo.pending(migrations(), history)?
```

`shazo.pending` は次の条件を厳格に検証します。

1. `history.len() <= plan.len()` であること（計画に存在しない未知の履歴が DB にある場合は `"database has unknown migrations"` で停止）。
2. `plan` 全体のバージョン番号が正かつ厳密単調増加で、`name`・`sql` が非空であること。
3. 適用済みの先頭プレフィックス各要素について、`version`、`name`、および `std.hash.sha256_text(m.sql)` で計算した SHA-256 チェックサムが `Applied` と完全一致すること。一致しない場合は `"migration history mismatch at version <N>"` を返して停止します。

一度適用したマイグレーションの SQL や名前を後から書き換えると確実に検出されるため、スキーマ変更は必ず末尾に新しいバージョン番号として追記してください。

## 適用 SQL バッチの生成（`migration_sql` / `migration_sql_for`）

未適用マイグレーション配列 `todo` を `shazo.migration_sql(todo)`（SQLite）または `shazo.migration_sql_for(dialect, todo)` に渡すと、DDL と履歴記録を 1 つのトランザクションにまとめた SQL 文字列が得られます。

- **SQLite (`Dialect.Sqlite`)**:
  - 先頭に `PRAGMA foreign_keys = ON;` と `BEGIN IMMEDIATE;` を付与
- **PostgreSQL (`Dialect.Postgres`)**:
  - 先頭に `BEGIN;` を付与
- **共通**:
  - 各マイグレーションの `m.sql`（末尾に `\n;`）に続けて、`INSERT INTO shazo_history(version, name, checksum) VALUES (<version>, '<escaped_name>', '<sha256>');` を出力（`name` 中の `'` は `''` にエスケープ）
  - 末尾に `COMMIT;` と適用件数を返す `SELECT <todo.len()>;` を出力

`sqlite3 -bail` または `psql -v ON_ERROR_STOP=1` でこのバッチを実行すると、途中の DDL が失敗した時点でコマンドが即座に中断して `COMMIT;` に到達せず、同一バッチ内の先行 DDL と `shazo_history` への記録がまとめてロールバックされます。

## 履歴テーブル（`shazo_history`）

`scripts/migrate.sh` は `up` 実行時に履歴テーブルが存在しない場合、方言に応じて次の定義で自動作成します。

**SQLite**:

```sql
CREATE TABLE IF NOT EXISTS shazo_history(
  version INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  checksum TEXT NOT NULL,
  applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
```

**PostgreSQL**:

```sql
CREATE TABLE IF NOT EXISTS shazo_history(
  version BIGINT PRIMARY KEY,
  name TEXT NOT NULL,
  checksum TEXT NOT NULL,
  applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

## `scripts/migrate.sh` の使い方

`scripts/migrate.sh` は、第 1 引数が `postgres://` または `postgresql://` で始まる場合に `psql`、それ以外の場合に `sqlite3` を使って `examples/schema` と連携します。

```text
usage: scripts/migrate.sh SQLITE_FILE|postgresql://... pending|up [VERSION]
```

### 未適用の確認（`pending`）

データベースを変更せず、未適用のバージョンと名前を一覧表示します。

```sh
scripts/migrate.sh "$tmp/app.sqlite3" pending
```

```text
1 create equipment and bookings
2 add booking note
```

### 適用（`up` / 上限バージョン指定）

`up` を実行すると未適用分をすべて適用し、適用した件数を標準出力に返します。第 3 引数に正の整数を指定すると、そのバージョン番号までを段階的に適用できます。

```sh
# バージョン 1 まで適用 -> "1" を出力
scripts/migrate.sh "$tmp/app.sqlite3" up 1

# 残りをすべて適用 -> "1" を出力
scripts/migrate.sh "$tmp/app.sqlite3" up

# すべて適用済みの状態で再実行 -> "0" を出力
scripts/migrate.sh "$tmp/app.sqlite3" up
```

### PostgreSQL への適用

PostgreSQL の場合は接続 URL を渡します。パスワードは URL に埋め込まず、`PGPASSWORD` 環境変数または `~/.pgpass` で指定してください。

```sh
export PGPASSWORD=$SHAZO_PG_PASSWORD
scripts/migrate.sh postgresql://shazo@127.0.0.1:5432/shazo pending
scripts/migrate.sh postgresql://shazo@127.0.0.1:5432/shazo up
```
