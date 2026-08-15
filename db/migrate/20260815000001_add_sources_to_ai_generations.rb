class AddSourcesToAiGenerations < ActiveRecord::Migration[8.1]
  def change
    change_table :ai_generations, bulk: true do |t|
      t.jsonb :source_note_ids, null: false, default: []
      t.jsonb :source_document_ids, null: false, default: []
    end
  end
end
