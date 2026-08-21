class CreateBenchmarkBriefs < ActiveRecord::Migration[8.1]
  def change
    create_table :benchmark_briefs do |t|
      t.references :autonomous_build, null: false, foreign_key: true, index: { unique: true }
      t.jsonb :comparable_product_names, null: false, default: []
      t.jsonb :user_provided_comparables, null: false, default: []
      t.jsonb :research_payload, null: false, default: {}
      t.text :summary_text
      t.bigint :generation_id

      t.timestamps
    end

    add_foreign_key :benchmark_briefs, :ai_generations, column: :generation_id
  end
end
