class AddClientAccessAndMilestoneComments < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :client_access, :integer, default: 0, null: false
    add_index :projects, :client_access
    change_column_default :projects, :client_access, from: 0, to: 1

    create_table :milestone_comments do |t|
      t.references :milestone, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false

      t.timestamps
    end

    add_index :milestone_comments, [ :milestone_id, :created_at ]
  end
end
