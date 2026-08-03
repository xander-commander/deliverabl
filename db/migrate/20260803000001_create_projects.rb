class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.string :client_name, null: false
      t.integer :source_type, null: false, default: 0
      t.string :gig_platform
      t.integer :role_type, null: false, default: 0
      t.string :other_role
      t.integer :billing_type, null: false, default: 0
      t.decimal :fixed_price, precision: 12, scale: 2
      t.decimal :hourly_rate, precision: 10, scale: 2
      t.decimal :hours_worked, precision: 8, scale: 2, null: false, default: 0
      t.date :deadline
      t.integer :visibility, null: false, default: 0
      t.string :client_email
      t.string :share_token, null: false
      t.datetime :last_shared_at
      t.timestamps
    end

    add_index :projects, :share_token, unique: true
    add_index :projects, "lower(client_email)", name: "index_projects_on_lower_client_email"
  end
end
