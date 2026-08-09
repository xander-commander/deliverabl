class AddDemoExpirationIndex < ActiveRecord::Migration[8.1]
  def change
    add_index :users, [ :demo_account, :demo_expires_at ]
  end
end
