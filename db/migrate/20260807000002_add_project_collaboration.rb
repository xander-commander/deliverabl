class AddProjectCollaboration < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :project_note, :text

    create_table :project_memberships do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :email, null: false
      t.integer :role, null: false, default: 0
      t.timestamps
    end
    add_index :project_memberships, [ :project_id, :email ], unique: true

    create_table :project_activities do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :action, null: false
      t.string :subject, null: false
      t.string :detail
      t.datetime :occurred_at, null: false
      t.timestamps
    end
    add_index :project_activities, [ :project_id, :occurred_at ]
  end
end
