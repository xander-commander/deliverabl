class AddBackgroundStateToAiGenerations < ActiveRecord::Migration[8.1]
  def change
    change_table :ai_generations, bulk: true do |t|
      t.jsonb :request_payload, null: false, default: {}
      t.jsonb :result_payload, null: false, default: {}
      t.datetime :started_at
      t.datetime :completed_at
    end

    add_index :ai_generations, :project_id,
      unique: true,
      where: "status = 0 AND feature = 0",
      name: "index_ai_generations_on_one_pending_project_plan"
  end
end
