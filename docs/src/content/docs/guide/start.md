---
title: 導入と最初のテーブル
description: Shazo の前提環境、パッケージ追加、最初のテーブル定義、および予約サンプルの実行手順を説明します。
---

Shazo（写像）は、Shiki Edition 2026 向けの SQLite / PostgreSQL マッピングおよびマイグレーションライブラリです。
ひとつの列定義から、以下をまとめて生成します。

- Shiki のレコード構造体と型付き CRUD・一覧検索関数（`models.shiki`）
- `std.db` の実行ポリシーに登録する名前付き SQL（`policy.json` / `policy.postgres.json`）
- SHA-256 チェックサムで履歴を照合するトランザクション付きマイグレーション SQL

## 前提環境

- **Shiki CLI**: `0.15.2` 以上（Shiki CLI 0.15.2 で動作確認済み）
- **Bash**: 付属スクリプト（`scripts/generate.sh`・`scripts/migrate.sh`）の実行に使用
- **データベース CLI**: マイグレーションの適用に `sqlite3` CLI（`-json` オプション対応版）または `psql`（PostgreSQL 16 で検証済み）
- **Git**: 予約サンプルの依存パッケージ（`michi`）の取得に使用

開発から実行まで Python などの追加ランタイムは不要です。

## プロジェクトへの追加

アプリケーションと同じ親ディレクトリに `shazo` リポジトリを配置し、アプリ側で追加します。

```sh
shiki add shazo --path ../shazo
```

`shiki.toml` には次のように記述されます（リポジトリ内の `examples/schema/shiki.toml` の例）。

```toml
[package]
name = "my_app"
version = "0.1.0"
edition = "2026"

[dependencies]
shazo = { path = "../shazo" }
```

## 最初のテーブル定義と生成

スキーマ定義用の小さなパッケージを用意し、`shazo.Table` と `shazo.column` でテーブルを定義して `shazo.generate` に渡します。

```shiki
import shazo

fn main() -> Result[Unit, String] effects { Console } {
  let equipment = shazo.Table {
    name: "equipment",
    row: "Equipment",
    key: shazo.column("id", shazo.Kind.Whole),
    fields: [
      shazo.column("name", shazo.Kind.Str),
    ],
  }

  let bundle = shazo.generate([equipment], [])?

  // 1 行目: std.db 用ポリシー JSON（SQLite）
  println(shazo.policy_json("app", "app.sqlite3", bundle.statements))
  // 2 行目以降: 生成された Shiki モジュール
  println(bundle.source)
  Ok(())
}
```

`shazo.generate` は `Result[shazo.Bindings, String]` を返し、成功すると `bundle.source`（レコード型と `equipment_insert` / `equipment_get` / `equipment_update` / `equipment_delete`）と `bundle.statements`（名前付き SQL の配列）の両方が揃います。

## 予約サンプルを試す

リポジトリには、設備（`equipment`）と予約（`bookings`）を扱う完全なサンプルが含まれています。

- `examples/schema/`: スキーマ定義とマイグレーション定義
- `examples/booking/`: 生成された `src/models.shiki` と `michi` を組み合わせた予約アプリ（待ち受けポートは開かず、プロセス内で HTTP ルーティングとトランザクションを検証）

リポジトリのルートディレクトリで、新しい一時ディレクトリを作って実行します（サンプルは固定 ID を書き込むため、実行ごとに空のディレクトリを使います）。

```sh
tmp=$(mktemp -d)
scripts/generate.sh "$tmp"
scripts/migrate.sh "$tmp/app.sqlite3" pending
scripts/migrate.sh "$tmp/app.sqlite3" up 1  # 初期テーブルを作成（1 件）
scripts/migrate.sh "$tmp/app.sqlite3" up    # note 列を追加（1 件）
scripts/migrate.sh "$tmp/app.sqlite3" up    # 適用済み（0 件）
shiki run examples/booking --locked --policy "$tmp/policy.json"
```

ポリシー内の `path: "app.sqlite3"` はポリシーファイル（`$tmp/policy.json`）のあるディレクトリを基準に解決されます。成功すると、標準出力に次のように表示されます。

```text
顕微鏡 O'Brien の予約
rollback OK
GET /bookings/:id OK
dispatch OK
```

## 日常のスキーマ変更ワークフロー

テーブルや列を変更するときは、次の 3 ステップを繰り返します。

1. スキーマパッケージ（例: `examples/schema/src/main.shiki`）の `bindings()` で現在の列構成を更新し、`migrations()` の末尾に新しいバージョン番号と DDL を追加します。
2. `scripts/generate.sh` を実行して `src/models.shiki` と `policy.json`（PostgreSQL を使う場合は `policy.postgres.json` も）を再生成し、**生成物を両方コミット**します。
3. 対象データベースに対して `scripts/migrate.sh DATABASE pending` で未適用一覧を確認し、`scripts/migrate.sh DATABASE up` で適用します。

次のページでは、テーブル・列・一覧クエリ・結合の定義方法と事前検証ルールを詳しく解説します。
