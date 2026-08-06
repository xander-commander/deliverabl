class UnifyUserAccountsAndTrackProjectViews < ActiveRecord::Migration[8.1]
  def up
    add_column :projects, :client_last_viewed_at, :datetime
    execute "UPDATE users SET role = 0 WHERE role = 1"
  end

  def down
    remove_column :projects, :client_last_viewed_at
  end
end
