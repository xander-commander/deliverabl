class AddMetricsToAiGenerations < ActiveRecord::Migration[8.1]
  def change
    change_table :ai_generations, bulk: true do |t|
      t.string :model
      t.string :provider_request_id
      t.integer :openai_elapsed_ms
      t.integer :input_tokens
      t.integer :output_tokens
      t.integer :total_tokens
      t.integer :document_bytes
      t.integer :extracted_text_characters
    end
  end
end
