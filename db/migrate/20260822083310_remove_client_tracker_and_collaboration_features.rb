class RemoveClientTrackerAndCollaborationFeatures < ActiveRecord::Migration[8.1]
  def up
    drop_table :milestone_comments
    drop_table :project_memberships
    drop_table :project_applications
    drop_table :project_subscriptions

    remove_column :projects, :client_access, :integer, default: 0, null: false
    remove_column :projects, :client_email, :string
    remove_column :projects, :client_last_viewed_at, :datetime
    remove_column :projects, :company_name, :string
    remove_column :projects, :enrollment_deadline, :date
    remove_column :projects, :gig_platform, :string
    remove_column :projects, :last_shared_at, :datetime
    remove_column :projects, :opportunity_poster, :integer, default: 0, null: false
    remove_column :projects, :participant_limit, :integer
    remove_column :projects, :project_details_mode, :integer, default: 0, null: false
    remove_column :projects, :project_kind, :integer, default: 0, null: false
    remove_column :projects, :share_token, :string, null: false
    remove_reference :projects, :source_opportunity, foreign_key: { to_table: :projects }
    remove_column :projects, :source_type, :integer, default: 0, null: false
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
