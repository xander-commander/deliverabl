class CreateAiGenerations < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_generations do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer :feature, null: false
      t.integer :status, null: false, default: 0
      t.datetime :generated_at, null: false
      t.string :provider_response_id
      t.string :error_code

      t.timestamps
    end

    add_index :ai_generations, [ :project_id, :generated_at ]
    add_index :ai_generations, [ :project_id, :status, :generated_at ], name: "index_ai_generations_for_quota"
  end
end
