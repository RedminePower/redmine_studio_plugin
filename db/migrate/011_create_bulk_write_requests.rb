# frozen_string_literal: true

class CreateBulkWriteRequests < ActiveRecord::Migration[6.1]
  def up
    # 全部取り消しの一括作成の依頼番号と、確定した結果（行の目印と作ったチケットの番号）。
    # 依頼番号の行はチケットを作る取引の中で書くので、全部取り消したときは残らない
    create_table :bulk_write_requests do |t|
      t.integer :user_id, null: false
      # 依頼番号は大文字と小文字を分ける（MySQL の既定の照合順序は分けないので、重複禁止の索引でぶつかる）
      if connection.adapter_name =~ /mysql|trilogy/i
        # DB の文字コードに合う _bin にする（utf8mb4 でない古い DB もあるため）
        t.string :request_id, null: false, limit: 64, collation: "#{connection.charset}_bin"
      else
        t.string :request_id, null: false, limit: 64
      end
      # 行ごとの番号・キー・チケット番号だけ（100 行でも十数 KB）なので、ふつうの text で足りる
      t.text :result
      t.datetime :created_on, null: false
    end
    add_index :bulk_write_requests, [:user_id, :request_id], unique: true
    add_index :bulk_write_requests, :created_on
  end

  def down
    drop_table :bulk_write_requests
  end
end
