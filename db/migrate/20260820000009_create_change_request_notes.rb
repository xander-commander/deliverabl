class CreateChangeRequestNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :change_request_notes do |t|
      t.references :change_request, null: false, foreign_key: true
      t.references :project_note, null: false, foreign_key: true

      t.timestamps
    end

    add_index :change_request_notes, [ :change_request_id, :project_note_id ], unique: true, name: "index_change_request_notes_uniqueness"
  end
end
