class AddAppliedAtToAiGenerations < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_generations, :applied_at, :datetime
  end
end
