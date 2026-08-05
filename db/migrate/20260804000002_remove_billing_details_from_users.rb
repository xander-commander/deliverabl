class RemoveBillingDetailsFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :billing_name, :string
    remove_column :users, :billing_email, :string
    remove_column :users, :billing_address, :text
  end
end
