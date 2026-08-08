require "set"

class AddIdentityAndFriendlyUrls < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :username, :string
    add_column :users, :time_zone, :string, default: "Pacific Time (US & Canada)", null: false
    add_column :users, :demo_account, :boolean, default: false, null: false
    add_column :users, :demo_expires_at, :datetime
    add_column :projects, :slug, :string

    backfill_usernames
    backfill_project_slugs

    change_column_null :users, :username, false
    change_column_null :projects, :slug, false
    add_index :users, "lower(username)", unique: true, name: "index_users_on_lower_username"
    add_index :users, :demo_account
    add_index :projects, [ :creator_id, :slug ], unique: true
  end

  def down
    remove_index :projects, [ :creator_id, :slug ]
    remove_index :users, :demo_account
    remove_index :users, name: "index_users_on_lower_username"
    remove_column :projects, :slug
    remove_column :users, :demo_expires_at
    remove_column :users, :demo_account
    remove_column :users, :time_zone
    remove_column :users, :username
  end

  private

  def backfill_usernames
    used = Set.new
    select_all("SELECT id, email FROM users ORDER BY id").each do |row|
      base = row["email"].split("@").first.parameterize(separator: "_").gsub(/[^a-z0-9_]/, "").first(24)
      base = "user" if base.length < 3
      candidate = base
      suffix = 2
      while used.include?(candidate) || select_value("SELECT 1 FROM users WHERE lower(username) = #{connection.quote(candidate)} LIMIT 1")
        candidate = "#{base.first(24)}_#{suffix}"
        suffix += 1
      end
      execute "UPDATE users SET username = #{connection.quote(candidate)} WHERE id = #{row['id'].to_i}"
      used << candidate
    end
  end

  def backfill_project_slugs
    used_by_creator = Hash.new { |hash, key| hash[key] = Set.new }
    select_all("SELECT id, creator_id, name FROM projects ORDER BY creator_id, id").each do |row|
      base = row["name"].parameterize.presence || "project"
      candidate = base
      suffix = 2
      while used_by_creator[row["creator_id"]].include?(candidate)
        candidate = "#{base}-#{suffix}"
        suffix += 1
      end
      execute "UPDATE projects SET slug = #{connection.quote(candidate)} WHERE id = #{row['id'].to_i}"
      used_by_creator[row["creator_id"]] << candidate
    end
  end
end
