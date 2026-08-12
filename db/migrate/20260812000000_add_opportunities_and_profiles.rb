class AddOpportunitiesAndProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :description, :text
    add_column :projects, :company_name, :string
    add_column :projects, :participant_limit, :integer
    add_column :projects, :enrollment_deadline, :date
    add_column :projects, :project_details_mode, :integer, default: 0, null: false
    add_reference :projects, :source_opportunity, foreign_key: { to_table: :projects }

    add_column :users, :business_name, :string
    add_column :users, :website_url, :string
    add_column :users, :profile_private, :boolean, default: false, null: false

    create_table :project_applications do |t|
      t.references :opportunity, null: false, foreign_key: { to_table: :projects }
      t.references :participant_project, null: false, foreign_key: { to_table: :projects }
      t.references :user, null: false, foreign_key: true
      t.integer :status, default: 0, null: false
      t.datetime :completed_at
      t.timestamps
    end

    add_index :project_applications, [ :opportunity_id, :user_id ], unique: true
    add_index :project_applications, :status
  end
end
