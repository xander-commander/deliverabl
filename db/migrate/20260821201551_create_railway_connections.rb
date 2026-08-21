class CreateRailwayConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :railway_connections do |t|
      t.bigint :user_id, null: false
      t.string :external_account_id, null: false
      t.string :account_name
      t.text :access_token
      t.datetime :access_token_expires_at
      t.text :refresh_token
      t.string :scope
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :railway_connections, :user_id
    add_index :railway_connections, [ :user_id, :external_account_id ], unique: true, name: "index_railway_connections_on_user_and_account"
    add_foreign_key :railway_connections, :users
  end
end
