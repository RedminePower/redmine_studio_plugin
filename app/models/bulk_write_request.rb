# frozen_string_literal: true

# 全部取り消しの一括作成の依頼番号。（利用者, 依頼番号）で重複を許さず、同じ番号の 2 回目は確定した結果を返す。
# 覚えるのは行の目印と作ったチケットの番号だけ（返すときにチケットを読み直す）
class BulkWriteRequest < ActiveRecord::Base
  # 確定した結果を持つ期間（docs には「少なくとも 24 時間」と書く）
  RETENTION = 24.hours
  REQUEST_ID_FORMAT = /\A[A-Za-z0-9_-]{1,64}\z/.freeze

  belongs_to :user

  scope :live, -> { where('created_on >= ?', RETENTION.ago) }

  # 期間を過ぎた行を 1 つの文で消す。失敗しても依頼は止めない
  def self.purge_expired
    expired = where('created_on < ?', RETENTION.ago)
    # 消す行があるときだけ書く（SQLite は、消す行が無くても DELETE で書き込みの鍵を待つ）
    expired.delete_all if expired.exists?
  rescue StandardError => e
    Rails.logger.error "bulk_write: failed to purge expired requests: #{e.class} #{e.message}"
  end

  # 確定した結果の行（{ 'index', 'op', 'key', 'issue_id' } の配列）
  def result_rows
    JSON.parse(result.to_s).fetch('rows', [])
  rescue JSON::ParserError
    []
  end
end
