class AddRolesAndBillingToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :role, :integer, null: false, default: 0
    add_column :users, :billing_name, :string
    add_column :users, :billing_email, :string
    add_column :users, :billing_address, :text
    add_index :users, :role
  end
end
