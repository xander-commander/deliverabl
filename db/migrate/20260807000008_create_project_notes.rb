class CreateProjectNotes < ActiveRecord::Migration[8.1]
  def up
    create_table :project_notes do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
    end
    add_index :project_notes, [ :project_id, :created_at ]

    execute <<~SQL
      INSERT INTO project_notes (project_id, user_id, body, created_at, updated_at)
      SELECT projects.id, projects.creator_id, projects.project_note, projects.updated_at, projects.updated_at
      FROM projects
      WHERE projects.project_note IS NOT NULL AND projects.project_note <> ''
    SQL
    remove_column :projects, :project_note, :text
  end

  def down
    add_column :projects, :project_note, :text
    execute <<~SQL
      UPDATE projects
      SET project_note = latest.body
      FROM (
        SELECT DISTINCT ON (project_id) project_id, body
        FROM project_notes
        ORDER BY project_id, created_at DESC
      ) latest
      WHERE projects.id = latest.project_id
    SQL
    drop_table :project_notes
  end
end
