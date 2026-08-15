class AddSourceReferencesToMilestoneItems < ActiveRecord::Migration[8.0]
  def change
    add_column :milestone_items, :source_references, :jsonb, null: false, default: []
  end
end
