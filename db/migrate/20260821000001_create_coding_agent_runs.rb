class CreateCodingAgentRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :coding_agent_runs do |t|
      t.references :ai_generation, null: false, foreign_key: true
      t.references :milestone, null: false, foreign_key: true
      t.references :build_environment, null: false, foreign_key: true
      t.integer :attempt_number, null: false, default: 1
      t.string :base_sha
      t.string :commit_sha
      t.jsonb :transcript, null: false, default: []
      t.jsonb :files_changed, null: false, default: []
      t.integer :status, null: false, default: 0

      t.timestamps
    end
  end
end
