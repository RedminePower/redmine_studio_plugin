# frozen_string_literal: true

class StudioSetting < ActiveRecord::Base
  belongs_to :created_by, class_name: 'User', foreign_key: 'created_by_id'
  belongs_to :updated_by, class_name: 'User', foreign_key: 'updated_by_id'
  belongs_to :deleted_by, class_name: 'User', foreign_key: 'deleted_by_id', optional: true

  has_many :assignments, class_name: 'StudioSettingAssignment', foreign_key: 'setting_id', dependent: :destroy
  has_many :histories, class_name: 'StudioSettingHistory', dependent: :destroy
  has_many :readable_projects, class_name: 'StudioSettingReadableProject', foreign_key: 'setting_id',
                               dependent: :delete_all

  # 本人の設定（1 人に 1 種類 1 つ・持ち主は scope_id の利用者）
  SCOPE_GLOBAL = 'global'
  SCOPE_USER = 'user'
  SCOPE_PROJECT = 'project'
  SCOPE_TYPES = [SCOPE_GLOBAL, SCOPE_PROJECT, SCOPE_USER].freeze

  # 読める範囲。members は範囲のプロジェクトのメンバーだけ（前からの動き）。
  # projects は選んだプロジェクトのメンバーも、all はログインしている人すべても読める。members 以外は project の範囲だけが持てる
  READABLE_MEMBERS = 'members'
  READABLE_PROJECTS = 'projects'
  READABLE_ALL = 'all'
  READABLE_SCOPES = [READABLE_MEMBERS, READABLE_PROJECTS, READABLE_ALL].freeze

  # 読める範囲のプロジェクトを一度に受けられる数（project_ids を受けるほかの API と同じ上限）
  MAX_READABLE_PROJECTS = 100

  # 文字列の列（string 型）の長さの上限。超えた値は、データベースによっては保存の時点で 500 になるので、検証で 422 にする
  MAX_STRING_LENGTH = 255

  # 長さ・プロジェクトの実在は、その値を書くときだけ確かめる（前からある行は、ほかの項目の更新や論理削除をそのまま通す）
  validates :name, presence: true
  validates :name, length: { maximum: MAX_STRING_LENGTH }, if: :will_save_change_to_name?
  validates :schema_type, presence: true
  validates :schema_type, length: { maximum: MAX_STRING_LENGTH }, if: :will_save_change_to_schema_type?
  validates :scope_type, presence: true
  # 大文字小文字の違う値（'USER' など）を通すと、本人の設定の守りが効かないレコードになるので、決まった値だけを受ける
  validates :scope_type, inclusion: { in: SCOPE_TYPES }, allow_blank: true
  validates :schema_version, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :scope_id, presence: true, if: :user_scope?
  validates :scope_id, presence: true, if: :project_reference_changed?
  # 検証の前に重複を見つける（作成の API ではコントローラーが今ある設定を 409 で返す）。
  # 確かめた直後に別の端末が作った場合は、データベースの重複禁止の索引（schema_type, owner_id）で止まる
  validates :schema_type, uniqueness: { scope: :owner_id }, if: :user_scope?
  validate :owner_must_be_user, on: :create, if: :user_scope?
  validate :project_must_exist, if: :project_reference_changed?
  validate :user_scope_immutable, on: :update
  validates :readable_scope, inclusion: { in: READABLE_SCOPES }
  validate :readable_scope_only_for_project
  validate :readable_project_ids_acceptable

  scope :not_deleted, -> { where(deleted_on: nil) }
  scope :deleted, -> { where.not(deleted_on: nil) }

  # global は全ログインユーザーに可視。project は当該プロジェクトのメンバーと、読める範囲に入る人。
  # user は、その人から持ち主が Redmine で見えるもの（visible_owners）だけ。admin は全件。
  scope :visible, ->(user = User.current) {
    next all if user&.admin?

    project_ids = user ? user.projects.pluck(:id) : []
    # 空配列は IN (-1) にして無マッチにする（.or の構造互換問題を避けるため SQL 文字列で組む）。
    # ほかの表と結合しても列がぶつからないよう、表の名前を付ける。
    # 読める範囲の表は JOIN でなく EXISTS で見る（行が重複しないように）
    where("#{table_name}.scope_type = ?" \
          " OR (#{table_name}.scope_type = ? AND (#{table_name}.scope_id IN (?)" \
          " OR #{table_name}.readable_scope = ?" \
          " OR (#{table_name}.readable_scope = ? AND EXISTS (SELECT 1 FROM #{StudioSettingReadableProject.table_name} rp" \
          " WHERE rp.setting_id = #{table_name}.id AND rp.project_id IN (?)))))" \
          " OR (#{table_name}.scope_type = ? AND #{table_name}.scope_id IN (?))",
          SCOPE_GLOBAL,
          SCOPE_PROJECT, project_ids.presence || [-1],
          user&.logged? ? READABLE_ALL : '',
          READABLE_PROJECTS, project_ids.presence || [-1],
          SCOPE_USER, visible_owners(user).select(:id))
  }

  # プロジェクト N で使える設定：global、範囲のプロジェクトが N、読める範囲が all、選んだプロジェクトに N がある project の設定。
  # 読めるかは visible で別に絞る
  scope :usable_in_project, ->(project_id) {
    where("#{table_name}.scope_type = ?" \
          " OR (#{table_name}.scope_type = ? AND (#{table_name}.scope_id = ?" \
          " OR #{table_name}.readable_scope = ?" \
          " OR (#{table_name}.readable_scope = ? AND EXISTS (SELECT 1 FROM #{StudioSettingReadableProject.table_name} rp" \
          " WHERE rp.setting_id = #{table_name}.id AND rp.project_id = ?))))",
          SCOPE_GLOBAL, SCOPE_PROJECT, project_id, READABLE_ALL, READABLE_PROJECTS, project_id)
  }

  # その人から Redmine で見える利用者（User.visible。本人を含み、有効な人だけ）。本人の設定を読めるかはこれで決める。
  # User.visible は匿名ユーザーも返しうるので、利用者（type 'User'）に絞る。
  # ログインしていなければ誰も見えない（User.none は Rails 6.1 で IN () という壊れた SQL になるので、1 = 0 で空にする）
  def self.visible_owners(user)
    return User.where('1 = 0') unless user&.logged?

    User.visible(user).where(type: 'User')
  end

  before_validation :sync_owner_id
  before_validation :compute_readable_project_ids
  after_save :sync_readable_projects
  before_create :set_timestamps
  before_update :update_timestamps
  before_update :increment_version

  def deleted?
    deleted_on.present?
  end

  def user_scope?
    scope_type == SCOPE_USER
  end

  def project_scope?
    scope_type == SCOPE_PROJECT
  end

  # project の範囲で、プロジェクトを付ける・付け替える保存か（作成、または scope_id・scope_type を変える）
  def project_reference_changed?
    project_scope? && (new_record? || will_save_change_to_scope_id? || will_save_change_to_scope_type?)
  end

  # 範囲を変える保存か（scope_type を変える、または project のままほかのプロジェクトへ付け替える）。
  # global・user の scope_id は範囲に関わらないので見ない
  def scope_reference_changed?
    will_save_change_to_scope_type? || (project_scope? && will_save_change_to_scope_id?)
  end

  def visible?(user = User.current)
    return true if user&.admin?
    return true if scope_type == SCOPE_GLOBAL
    # 本人の設定は、その人から持ち主が Redmine で見えるときだけ（見えない持ち主の、設定の名前と中身を出さない）
    return self.class.visible_owners(user).where(id: scope_id).exists? if user_scope?

    return false unless project_scope?
    return true if scope_member?(user)
    return true if readable_scope == READABLE_ALL && user&.logged?
    return false unless readable_scope == READABLE_PROJECTS && user&.logged?

    readable_projects.where(project_id: user.projects.select(:id)).exists?
  end

  # 書き換え（作成・更新・削除・割り当て・履歴の操作）ができるか。
  # 本人の設定は本人と管理者だけ。project の範囲は範囲のプロジェクトのメンバーと管理者だけ（読める範囲の人は読むだけ）。
  # global はログインしている人なら書ける（前からの動き）
  def editable?(user = User.current)
    return user.present? && user.logged? && (user.admin? || scope_id == user.id) if user_scope?
    return user&.admin? || scope_member?(user) if project_scope?

    visible?(user)
  end

  # 読める範囲のプロジェクト（読む人から見えるものだけ。返事の {id, name} に使う）
  def visible_readable_project_refs(user = User.current)
    return [] unless readable_scope == READABLE_PROJECTS

    Project.visible(user).where(id: readable_projects.select(:project_id)).order(:id).to_a
  end

  # 書き込みで受けた読める範囲のプロジェクト。nil は「送られていない＝変えない」。
  # 検証（readable_project_ids_acceptable）と保存の後の書き込み（sync_readable_projects）で使う
  def assign_readable_project_ids(ids, user)
    @requested_readable_project_ids = ids.nil? ? nil : ids.map(&:to_i).uniq
    @readable_projects_written_by = user
  end

  # 持ち主と種類で本人の設定を引く（削除済みも含む）
  def self.find_user_setting(owner_id, schema_type)
    find_by(scope_type: SCOPE_USER, owner_id: owner_id, schema_type: schema_type)
  end

  # 作る。保存と履歴の作成を 1 つの取引で行う。
  # 戻り値は :created（作った）・:exists（本人の設定が既にある）・:invalid（検証で断られた。errors 付き）。
  # 本人の設定は、先に今ある設定を確かめる（2 台同時の初回保存など）。
  # 確かめた直後に別の端末が作った場合は、検証かデータベースの重複禁止の索引で断られるので、そのときも :exists にする
  def create_with_history(user, comment: nil)
    return :exists if user_scope? && existing_user_setting

    saved = false
    self.class.transaction do
      saved = save
      create_history('create', user, comment: comment) if saved
    end
    return :created if saved

    user_scope? && existing_user_setting ? :exists : :invalid
  rescue ActiveRecord::RecordNotUnique
    raise unless user_scope?

    :exists
  end

  # 同じ持ち主・同じ種類の、今ある本人の設定（無ければ nil）
  def existing_user_setting
    self.class.find_user_setting(scope_id, schema_type)
  end

  # 更新する。行を押さえてから attrs を当てて保存し、履歴も同じ取引の中で作る。
  # expected_version を添えたときは、押さえた後で今の版と比べる（版の確認と保存の間に別の書き込みが入らないように）。
  # readable_project_ids は読める範囲のプロジェクト（nil は変えない）。
  # 戻り値は :saved・:conflict（版が古い）・:forbidden（管理者でないのに範囲を変えようとした）・:invalid（検証で断られた。errors 付き）
  def update_with_history(attrs, user, expected_version: nil, comment: nil, readable_project_ids: nil)
    result = :invalid
    self.class.transaction do
      lock!
      if !expected_version.nil? && version != expected_version
        result = :conflict
        raise ActiveRecord::Rollback
      end

      self.attributes = attrs
      # 読める範囲のプロジェクトは、押さえた後の今の一覧に重ねる（見えないものを残すため）
      assign_readable_project_ids(readable_project_ids, user)
      # 範囲を変えられるのは管理者だけ（変えると、前の範囲の版の中身が新しい範囲の人に見えるため）
      if scope_reference_changed? && !user.admin?
        result = :forbidden
        raise ActiveRecord::Rollback
      end
      self.updated_by = user
      if save
        # 削除の取り消しは復元の API だけで行う（attrs に deleted_on は入れない）
        create_history('update', user, comment: comment)
        result = :saved
      end
    end
    result
  end

  # 行を押さえてから書く（同時の更新と版の数がぶつからないように）。履歴も同じ取引の中で作る
  def soft_delete(user, comment: nil)
    saved = false
    with_lock do
      self.deleted_on = Time.current
      self.deleted_by = user
      saved = save
      create_history('delete', user, comment: comment) if saved
    end
    saved
  end

  # Create a history record
  # @param change_type [String] 'create', 'update', 'delete', 'undelete', 'restore'
  # @param user [User] The user who made the change
  # @param comment [String, nil] Optional comment
  # @param restored_from_version [Integer, nil] Version number when restoring
  def create_history(change_type, user, comment: nil, restored_from_version: nil)
    # 本人の設定は自動保存で頻繁に書かれるので、履歴を残さない
    return if user_scope?

    self.class.transaction do
      # Mark previous current history as not current
      histories.where(is_current: true).update_all(is_current: false)

      # Calculate next version number
      next_version = (histories.maximum(:version) || 0) + 1

      histories.create!(
        name: name,
        schema_type: schema_type,
        scope_type: scope_type,
        scope_id: scope_id,
        readable_scope: readable_scope,
        # 書いた後の値を写す（見えないプロジェクトも含めて全部。返すときに読む人から見えるものだけに絞る）
        readable_project_ids: (readable_scope == READABLE_PROJECTS ? readable_projects.pluck(:project_id).sort : []).to_json,
        payload: payload,
        schema_version: schema_version,
        version: next_version,
        change_type: change_type,
        restored_from_version: restored_from_version,
        comment: comment,
        is_current: true,
        changed_on: Time.current,
        changed_by: user
      )
    end
  end

  # Restore from a specific history version
  # @param version [Integer] The version to restore from
  # @param user [User] The user who is restoring
  # @param comment [String, nil] Optional comment
  # @return [Boolean] true if successful
  def restore_from_version(version, user, comment: nil)
    history = histories.find_by(version: version)
    return false unless history

    saved = false
    # 行を押さえてから書く（同時の更新と版の数がぶつからないように）。履歴も同じ取引の中で作る
    with_lock do
      # Determine change_type based on current state
      was_deleted = deleted?
      change_type = was_deleted ? 'undelete' : 'restore'

      # Restore payload and schema_version from history
      # Note: name is NOT restored (user may have customized it)
      self.payload = history.payload
      self.schema_version = history.schema_version
      self.updated_by = user
      self.updated_on = Time.current

      # If was deleted, also clear deletion info
      if was_deleted
        self.deleted_on = nil
        self.deleted_by = nil
      end

      saved = save
      create_history(change_type, user, comment: comment, restored_from_version: version) if saved
    end
    saved
  end

  # 履歴の最新の通し番号（設定の version＝書き込みのたびに進む数とは別物）
  def current_history_version
    histories.maximum(:version) || 0
  end

  private

  # 範囲のプロジェクトのメンバーか（公開プロジェクトの非メンバーのロールは数えない。前からの判定）
  def scope_member?(user)
    project_scope? && scope_id.present? && user.present? && user.member_of?(Project.find_by(id: scope_id))
  end

  # 保存する読める範囲のプロジェクトを決めて @readable_project_ids_to_save に置く（nil は書き換えない）。
  # 書く人から見えないプロジェクトは、送られてこなくても消さない（見えない人の［保存］で、ほかの人が足したものが消えないように）。
  # 送られたものは、書く人から見えるかを確かめる（見えない・無いものは、今の一覧にあっても検証で断る。
  # 今の一覧にあるかどうかで答えを変えると、見えないプロジェクトが一覧にあるかを探れてしまう）
  def compute_readable_project_ids
    @readable_project_ids_to_save = nil
    @readable_project_ids_not_found = []

    if readable_scope != READABLE_PROJECTS
      # projects から外したら一覧を空にする
      @readable_project_ids_to_save = [] if !new_record? && readable_scope_in_database == READABLE_PROJECTS
      return
    end

    requested = @requested_readable_project_ids
    # 一覧を送られず、範囲も付け替えないなら、書き換えない
    return if requested.nil? && !new_record? && !will_save_change_to_scope_id?

    current = new_record? ? [] : readable_projects.pluck(:project_id)
    ids =
      if requested.nil?
        current
      else
        visible = Project.visible(@readable_projects_written_by).where(id: current | requested).pluck(:id)
        @readable_project_ids_not_found = requested - visible
        (requested & visible) | (current - visible)
      end
    # 範囲のプロジェクトはもともと読めるので、一覧に持たない
    ids -= [scope_id.to_i] if scope_id.present?
    @readable_project_ids_to_save = ids.sort
  end

  # 保存の後に、読める範囲の表を決めた一覧にそろえる（同じ取引の中）
  def sync_readable_projects
    ids = @readable_project_ids_to_save
    @requested_readable_project_ids = nil
    @readable_project_ids_to_save = nil
    return if ids.nil?

    current = readable_projects.pluck(:project_id)
    removed = current - ids
    readable_projects.where(project_id: removed).delete_all if removed.any?
    (ids - current).each { |project_id| readable_projects.create!(project_id: project_id) }
    readable_projects.reset
  end

  # members 以外の読める範囲は、project の範囲だけが持てる
  def readable_scope_only_for_project
    return if project_scope? || readable_scope == READABLE_MEMBERS || !READABLE_SCOPES.include?(readable_scope)

    errors.add(:readable_scope, :only_for_project)
  end

  def readable_project_ids_acceptable
    requested = @requested_readable_project_ids
    return if requested.nil?

    if readable_scope != READABLE_PROJECTS
      errors.add(:readable_project_ids, :only_for_projects)
    elsif requested.size > MAX_READABLE_PROJECTS
      errors.add(:readable_project_ids, :too_many, count: MAX_READABLE_PROJECTS)
    elsif @readable_project_ids_not_found.present?
      errors.add(:readable_project_ids, :project_not_found, ids: @readable_project_ids_not_found.join(', '))
    end
  end

  def set_timestamps
    self.created_on = Time.current
    self.updated_on = Time.current
  end

  def update_timestamps
    self.updated_on = Time.current
  end

  # 書き込みが成功するたびに 1 進める（作成時は既定値の 1）
  def increment_version
    self.version = (version || 0) + 1
  end

  # 持ち主の正は scope_id。owner_id は重複禁止の索引（schema_type, owner_id）のための写しで、本人の設定のときだけ持つ。ほかの範囲は NULL
  def sync_owner_id
    self.owner_id = user_scope? ? scope_id : nil
  end

  # 本人の設定の持ち主は、実在する利用者（グループ・匿名は除く）
  def owner_must_be_user
    return if scope_id.blank?

    errors.add(:scope_id, :user_not_found) unless User.where(id: scope_id, type: 'User').exists?
  end

  # project の範囲は、実在するプロジェクトに付ける（無いと、どのプロジェクトにも属さない設定が残る）
  def project_must_exist
    return if scope_id.blank?

    errors.add(:scope_id, :project_not_found) unless Project.where(id: scope_id).exists?
  end

  # 本人の設定は、範囲・持ち主・種類を変えない。ほかの範囲を本人の設定に変えることもしない
  def user_scope_immutable
    if scope_type_changed? && (scope_type_was == SCOPE_USER || scope_type == SCOPE_USER)
      errors.add(:scope_type, :invalid)
    elsif user_scope? && (scope_id_changed? || schema_type_changed?)
      errors.add(:base, 'scope_id and schema_type of a user setting cannot be changed')
    end
  end
end
