class CreateQaReports < ActiveRecord::Migration[8.1]
  def change
    create_table :qa_reports do |t|
      t.references :autonomous_build, null: false, foreign_key: true
      t.references :milestone, null: true, foreign_key: true
      t.integer :kind, null: false, default: 0
      t.integer :status, null: false, default: 0
      t.integer :attempt_number, null: false, default: 1
      t.bigint :generation_id
      t.jsonb :checks_payload, null: false, default: {}
      t.jsonb :findings, null: false, default: []

      t.timestamps
    end

    add_foreign_key :qa_reports, :ai_generations, column: :generation_id
  end
end
